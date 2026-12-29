#! /usr/bin/env bash
source ./routines/lib.sh

require_host_age_key "$NIXOS_CONF"
nh os boot . -H "$NIXOS_CONF"
