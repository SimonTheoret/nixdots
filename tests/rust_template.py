import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

TEMPLATE = Path(__file__).resolve().parents[1] / "templates" / "rust"
PROJECT = "rust-template-smoke"
HELLO = "Hello, world!"


def nix(project: Path | None, command: str, *args: str, capture: bool = False) -> str:
    result = subprocess.run(
        ["nix", command, "--no-update-lock-file", *args],
        cwd=project,
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
    )
    return result.stdout or ""


def expect_failure(project: Path, command: str, output: str, diagnostic: str) -> None:
    result = subprocess.run(
        ["nix", command, "--no-update-lock-file", output],
        cwd=project,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.returncode == 0 or diagnostic not in result.stderr:
        raise RuntimeError(
            f"Expected {output} to report {diagnostic!r}\n{result.stderr}"
        )
    print(f"{output} reported {diagnostic!r}", flush=True)


def outputs(project: Path, attr: str) -> set[str]:
    return set(
        json.loads(
            nix(
                project,
                "eval",
                "--json",
                f".#{attr}",
                "--apply",
                "builtins.attrNames",
                capture=True,
            )
        )
    )


def require_outputs(actual: set[str], required: set[str]) -> None:
    missing = required - actual
    if missing:
        raise RuntimeError(f"Missing flake outputs: {', '.join(sorted(missing))}")


def initialize_project(project: Path, system: str) -> None:
    shutil.copytree(TEMPLATE, project)
    toolchain = project / "rust-toolchain.toml"
    config = toolchain.read_text()
    if not re.search(r"(?m)^\s*channel\s*=", config):
        expect_failure(
            project,
            "eval",
            f"path:.#devShells.{system}.ci.drvPath",
            "Set toolchain.channel",
        )
        toolchain.write_text(
            config.replace("[toolchain]", '[toolchain]\nchannel = "stable"', 1)
        )

    package = f"path:.#packages.{system}.default.drvPath"
    expect_failure(project, "eval", package, "Create and track Cargo.toml")
    nix(
        project,
        "develop",
        "path:.#ci",
        "--command",
        "cargo",
        "init",
        "--bin",
        "--vcs",
        "none",
        "--name",
        PROJECT,
    )
    expect_failure(project, "eval", package, "Generate and track Cargo.lock")
    nix(
        project,
        "develop",
        "path:.#ci",
        "--command",
        "cargo",
        "generate-lockfile",
        "--offline",
    )

    (project / ".cargo" / "audit.toml").unlink(missing_ok=True)
    (project / "tests").mkdir()
    (project / "tests" / "hello_world.rs").write_text(r"""#[test]
fn prints_hello_world() {
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_rust-template-smoke"))
        .output()
        .unwrap();
    assert!(output.status.success());
    assert_eq!(output.stdout, b"Hello, world!\n");
}
""")
    subprocess.run(["git", "init", "--quiet"], cwd=project, check=True)
    subprocess.run(["git", "add", "--all"], cwd=project, check=True)


def check_project(project: Path, system: str) -> None:
    linux = system.endswith("-linux")
    checks = outputs(project, f"checks.{system}")
    required = {
        "cargo-expand",
        "cargo-insta",
        "cargo-llvm-cov",
        "cargo-nextest",
        "clippy",
        "fmt",
        "test",
    }
    if linux:
        required.add("vm")
    require_outputs(checks, required | {"cargo-audit", "cargo-deny"})
    failures = {
        "cargo-audit": "Set advisories.ignore in .cargo/audit.toml",
        "cargo-deny": "Set sources.unknown-git in deny.toml",
        "cargo-vet": "does not provide attribute",
    }
    for check, diagnostic in failures.items():
        expect_failure(project, "build", f".#checks.{system}.{check}", diagnostic)
    nix(
        project,
        "build",
        "--no-link",
        "--keep-going",
        "--print-build-logs",
        *(f".#checks.{system}.{check}" for check in sorted(checks - failures.keys())),
    )

    packages = outputs(project, f"packages.{system}")
    require_outputs(
        packages, {"default", "static", "dockerImage"} if linux else {"default"}
    )
    nix(
        project,
        "build",
        "--no-link",
        "--keep-going",
        "--print-build-logs",
        *(f".#packages.{system}.{package}" for package in sorted(packages)),
    )
    if nix(project, "run", ".", capture=True).strip() != HELLO:
        raise RuntimeError("The packaged Hello World binary returned unexpected output")

    shells = outputs(project, f"devShells.{system}")
    require_outputs(shells, {"default", "ci"})
    for shell in sorted(shells):
        nix(
            project,
            "develop",
            f".#devShells.{system}.{shell}",
            "--command",
            "cargo",
            "--version",
        )
    for app in sorted(outputs(project, f"apps.{system}")):
        nix(project, "run", f".#apps.{system}.{app}", "--", "--help", capture=True)
    nix(project, "build", "--no-link", f".#formatter.{system}")

    if linux and (github_output := os.environ.get("GITHUB_OUTPUT")):
        image = nix(
            project,
            "eval",
            "--raw",
            f".#packages.{system}.dockerImage.outPath",
            capture=True,
        )
        with Path(github_output).open("a") as output:
            output.write(f"image={image}\n")


def main() -> None:
    with tempfile.TemporaryDirectory(dir=os.environ.get("RUNNER_TEMP")) as directory:
        project = Path(directory) / PROJECT
        system = nix(
            None,
            "eval",
            "--impure",
            "--raw",
            "--expr",
            "builtins.currentSystem",
            capture=True,
        )
        initialize_project(project, system)
        check_project(project, system)


if __name__ == "__main__":
    main()
