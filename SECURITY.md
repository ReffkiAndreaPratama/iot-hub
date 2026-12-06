# Security Policy

## Supported versions

IOT Hub is a single-branch project; the latest commit on `main` is supported.

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Use GitHub's private vulnerability reporting: go to the repository's **Security** tab and
click **Report a vulnerability**. Include:

- a description of the problem and its impact,
- steps to reproduce,
- affected file/endpoint,
- a suggested fix if you have one.

You can expect an initial response within a few days. Credit will be given in the fix
unless you prefer to stay anonymous.

## Scope and threat model

IOT Hub is meant for a **trusted local network**:

- It listens on all interfaces on the chosen port with **no authentication**.
  Anyone who can reach the port can read sensor data, toggle relays, and create,
  change or delete automation rules (which can call arbitrary HTTP URLs configured
  in `hub.json`).
- Relay URLs come from `config/hub.json`, never from the network - but whoever can
  edit that file controls what the hub calls.
- It must never be exposed directly to the internet. Put it behind a trusted VPN if
  you need remote access.
- The device URL fetched from the network is returned as a message only; it is not
  rendered as HTML.

Reports about missing authentication on a public network are considered known design
limitations; reports about path traversal, command injection, or similar are in scope
and very welcome.
