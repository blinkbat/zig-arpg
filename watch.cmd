@echo off
"%~dp0build.cmd" check --watch -fincremental --cache-dir .zig-cache/watch %*
