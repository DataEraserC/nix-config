# Downstream SSH hardening for idols-ai.
#
# This host's only public entry point is the cpolar tunnel, which rewrites every
# remote peer to 127.0.0.1. Two consequences are addressed here; the shared
# upstream module (modules/nixos/base/ssh.nix) stays untouched.
#
#   - Authentication is already key-only there
#     (PasswordAuthentication/KbdInteractiveAuthentication = false), so the one
#     thing an unauthenticated client can still probe is the username oracle:
#     a scan offered 150 distinct names in the incident of 2026-11-30.
#     AllowUsers rejects everything but the single account that is actually
#     reachable, before authentication starts.
#
#   - OpenSSH's PerSourcePenalties keys penalties on the peer address. Through
#     the tunnel every client - attacker and ourselves alike - shares
#     127.0.0.1, so a scan that trips the penalty locks us out with the attacker.
#     That is not theoretical: the journal shows
#       sshd[3152]: srclimit_penalise: 127.0.0.1/32: activating ipv4 penalty
#                   of 19.777 seconds for penalty: attempted authentication by
#                   invalid user
#     With passwords off it cannot prevent an intrusion, only cost availability,
#     so it is disabled and MaxStartups bounds concurrency instead.
#
# Deployment is local (nixos-rebuild); idols-ai is not a colmena node, so
# restricting the login name to `nixos` does not cut off any deploy channel.
{
  services.openssh.settings = {
    # Only the real login account may reach the authentication stage.
    AllowUsers = [ "nixos" ];

    # No source-keyed penalties: the tunnel collapses every peer into one address.
    PerSourcePenalties = "no";

    # start:rate:full - 10 unauthenticated connections, then a 30% drop chance,
    # refusing everything at 60. Bounds connection floods without a per-IP lock.
    MaxStartups = "10:30:60";
  };
}
