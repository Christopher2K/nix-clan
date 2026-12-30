# SMTP relay on `lab-2`

The native NixOS container named `smtp-relay` provides outbound-only SMTP for LAN
applications at `192.168.1.104:25`. Postfix accepts messages from trusted LAN
clients, queues them locally, and relays them through SMTP2GO using authenticated
and certificate-verified TLS on `mail.smtp2go.com:587`.

Applications send from `hey@notifications.coollab.dev`. The container has no
inbound mailboxes or public listener. A LAN-only Mailpit dashboard archives
outgoing messages for inspection. Do not add a router port-forward for either
service.

## SMTP2GO and DNS setup

1. Create an SMTP2GO account.
2. Under **Sending > Verified Senders > Sender domains**, add
   `notifications.coollab.dev`.
3. Add the three CNAME records supplied by SMTP2GO to the `coollab.dev` DNS zone.
   They cover domain verification, the SMTP2GO-managed return path/SPF, and DKIM.
   Do not replace the existing SPF record for `coollab.dev`.
4. Wait until SMTP2GO reports that the sender domain is verified.
5. Add this DMARC record for initial monitoring:

   | Field | Value |
   | --- | --- |
   | Name | `_dmarc.notifications` |
   | Type | `TXT` |
   | Value | `v=DMARC1; p=none` |

   After confirming that legitimate mail passes SPF, DKIM, and DMARC, tighten the
   policy to `p=quarantine` or `p=reject` as appropriate.
6. Under **Sending > SMTP Users**, create a dedicated SMTP user for this relay.
   Use its username and password when generating the Clan secret below. This is
   an SMTP user, not an SMTP2GO API key.

No MX record is required for outbound delivery. Replies to
`hey@notifications.coollab.dev` are not received by this container. Applications
should set a monitored `Reply-To` address when replies are wanted.

## Network access

The initial Postfix `mynetworks` allowlist is `192.168.1.0/24`, plus container
loopback. Port 25 is intentionally unauthenticated and unencrypted between
approved LAN applications and the container; the upstream SMTP2GO connection
always uses authentication and verified TLS.

Before deployment, confirm that `192.168.1.104` is unused and outside the DHCP
allocation range. To reduce access further, replace `192.168.1.0/24` in
`machines/lab-2/containers/smtp-relay.nix` with individual application addresses
using `/32` suffixes. Do not remove the loopback entries.

## Generate the upstream secret

After creating the SMTP2GO SMTP user, run:

```bash
clan vars generate lab-2 --generator smtp2go-relay --flake path:.
```

The generator prompts for the username and password and produces a Postfix
`texthash` map. Only the combined map is persisted as an encrypted Clan secret;
the individual prompt values are not stored separately. The deployed file is
read-only to the container and readable only by root and Postfix through NixOS's
reserved UID/GID 13.

Regenerate it when rotating the SMTP2GO credential:

```bash
clan vars generate lab-2 --generator smtp2go-relay --regenerate --flake path:.
```

Then reload Postfix inside the container:

```bash
sudo nixos-container run smtp-relay -- systemctl reload postfix.service
```

## Deploy

Validate locally, generate the secret, and deploy:

```bash
nix flake check path:. --no-build
clan vars generate lab-2 --generator smtp2go-relay --flake path:.
clan vars generate lab-2 --generator mailpit-ui --flake path:.
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The `path:.` reference includes new files before they are tracked by Git. The
explicit target builds on `lab-2` and avoids relying on LAN DNS for
`lab-2.coollab.dev` when deploying from the macOS administration machine.

The shared `storage/containers` dataset must already exist. Persistent service
state is mapped as follows:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/smtp-relay/postfix` | `/var/lib/postfix` | Mail queue and operational state |
| `/storage/containers/smtp-relay/mailpit` | `/var/lib/mailpit` | Local outgoing-message archive |

The container starts only after `storage-containers.mount` is available. Queued
messages therefore survive container restarts and recreation.

## Application settings

Use these settings in each approved LAN application:

| Setting | Value |
| --- | --- |
| SMTP host | `192.168.1.104` |
| SMTP port | `25` |
| Encryption | None for the LAN hop |
| Authentication | None for the LAN hop |
| From address | `hey@notifications.coollab.dev` |
| Reply-To | A monitored address, if replies are wanted |

Do not configure applications with the SMTP2GO username or password. Those
credentials belong only to the relay container.

## Local outgoing-message dashboard

Mailpit provides a basic-authenticated dashboard at:

```text
http://192.168.1.104:8025
```

Postfix BCCs every newly submitted message to `archive@mailpit.local`. A dedicated
Postfix transport delivers that copy to Mailpit over container loopback with the
SMTP2GO TLS and SASL settings disabled only for this local hop. Original messages
continue through SMTP2GO unchanged. Mailpit's SMTP listener is not exposed to the
LAN.

The dashboard stores full message contents, which can include password-reset
links and other sensitive data. Keep it inaccessible outside the trusted LAN and
do not expose it through a router or public tunnel. HTTP basic authentication is
used on the LAN hop, so use the dashboard only on a trusted network.

The archive retains at most 500 messages and removes messages older than 30 days.
Only messages sent after Mailpit is enabled are archived; Postfix cannot recover
the contents of earlier deliveries.

Generate the dashboard credential before deploying it:

```bash
clan vars generate lab-2 --generator mailpit-ui --flake path:.
```

Retrieve the generated `admin:password` pair:

```bash
clan vars get lab-2 mailpit-ui/ui-auth
```

To rotate the credential, regenerate the var, deploy it, and restart Mailpit:

```bash
clan vars generate lab-2 --generator mailpit-ui --regenerate --flake path:.
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
sudo nixos-container run smtp-relay -- systemctl restart mailpit-archive.service
```

The password file is passed to Mailpit through a systemd credential, so its
service user does not need direct access to the host secret.

## Verification

Check the container and Postfix service from `lab-2`:

```bash
sudo systemctl status container@smtp-relay.service
sudo nixos-container run smtp-relay -- systemctl --failed
sudo nixos-container run smtp-relay -- systemctl status postfix.service
sudo nixos-container run smtp-relay -- systemctl status mailpit-archive.service
sudo nixos-container run smtp-relay -- postconf -n
```

Send a test from an approved LAN client. With `swaks` available, run:

```bash
swaks \
  --server 192.168.1.104 \
  --port 25 \
  --from hey@notifications.coollab.dev \
  --to recipient@example.com \
  --h-Subject 'Coollab SMTP relay test' \
  --body 'Postfix via SMTP2GO'
```

Replace `recipient@example.com` with a real external test recipient. Confirm that:

- SMTP2GO's activity report shows the message.
- Mailpit shows the archived copy in its dashboard.
- The recipient receives it from `hey@notifications.coollab.dev`.
- Received headers show passing SPF, DKIM, and DMARC.
- A client outside `mynetworks` cannot relay.

## Queue operations and troubleshooting

Inspect the queue and recent logs:

```bash
sudo nixos-container run smtp-relay -- postqueue -p
sudo nixos-container run smtp-relay -- journalctl -u postfix.service -n 100 --no-pager
```

Request another delivery attempt after an upstream outage:

```bash
sudo nixos-container run smtp-relay -- postqueue -f
```

If messages remain queued, check container DNS and outbound connectivity to
`mail.smtp2go.com:587`, then verify the SMTP2GO credential and sender-domain
status. Postfix logs identify TLS verification, authentication, and provider
rejection failures.

Removing the container declaration does not remove the persistent queue, Mailpit
archive, or Clan secrets. Stop the container and review those separately before
deleting any state.
