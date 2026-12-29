#!/bin/sh
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

exec diff -u "$1" "$2"
