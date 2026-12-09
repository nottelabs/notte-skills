---
name: account-management
description: Guide to managing personas and vaults for authentication
---

# Account Management Reference

Complete guide to managing personas and vaults for authentication and identity management.

## Overview

Notte provides two complementary systems for managing identities and credentials:

| Feature | Personas | Vaults |
|---------|----------|--------|
| Purpose | Auto-generated test identities | Store your own credentials |
| Email | Platform-generated inbox | Your email addresses |
| Credentials | Auto-managed | User-provided |
| Use case | Testing, signups | Login to existing accounts |

## Notte Personas

Personas are auto-generated identities with real email addresses. Perfect for:
- Testing signup flows
- Creating test accounts
- Receiving verification codes
- End-to-end testing

### Creating Personas

```bash
# Basic persona (email only)
notte personas create

# With associated vault for credentials
notte personas create --create-vault

# With a phone number - GATED, see below
notte personas create --create-phone-number
```

> **`--create-phone-number` is gated and will fail on a standard account.**
> Phone-number provisioning is unlocked per-account by the Notte team. Treat a
> failure here as an account entitlement, not a transient error - do not retry
> or attempt a workaround. To request access, book a 15-minute call at
> <https://cal.com/pintoa/15mins>. Until it is unlocked, personas have an email
> inbox only, and `notte personas sms` has nothing to return.

### Managing Personas

```bash
# List all personas
notte personas list

# With pagination and filters
notte personas list --page 1 --page-size 20   # deleted personas are already hidden

# View persona details
notte personas show --persona-id <persona-id>

# Rename a persona
notte personas update --persona-id <persona-id> --name "checkout tester"

# Delete persona
notte personas delete --persona-id <persona-id>
```

### Receiving Emails

Personas have real email inboxes that receive messages:

```bash
# List emails received by persona
notte personas emails --persona-id <persona-id>
```

Example response:
```json
{
  "emails": [
    {
      "id": "email_123",
      "from": "noreply@example.com",
      "subject": "Verify your email",
      "received_at": "2024-01-15T10:30:00Z",
      "body": "Your verification code is: 123456"
    }
  ]
}
```

### Receiving SMS (gated feature)

Requires a persona created with `--create-phone-number`, which is unlocked
per-account by the Notte team. Book a call at <https://cal.com/pintoa/15mins> to
request access. If it is not unlocked, tell the user plainly and fall back to an
email-based verification flow where the target site supports one.

```bash
# List SMS messages
notte personas sms --persona-id <persona-id>
```

Example response:
```json
{
  "messages": [
    {
      "id": "sms_456",
      "from": "+1234567890",
      "body": "Your verification code is 789012",
      "received_at": "2024-01-15T10:31:00Z"
    }
  ]
}
```

### Persona Workflow Example

```bash
# Create persona for testing
PERSONA=$(notte personas create --create-vault -o json)
PERSONA_ID=$(echo "$PERSONA" | jq -r '.id')
EMAIL=$(echo "$PERSONA" | jq -r '.email')

# Start browser session and capture its ID
SESSION_ID=$(notte sessions start -o json | jq -r '.session_id')

# Fill signup form
notte page goto --session-id "$SESSION_ID" "https://example.com/signup"
notte page observe --session-id "$SESSION_ID"
notte page fill --session-id "$SESSION_ID" "I1" "$EMAIL"
notte page click --session-id "$SESSION_ID" "B1"

# Wait for verification email
sleep 10

# Get verification code from email
CODE=$(notte personas emails --persona-id "$PERSONA_ID" -o json | \
  jq -r '.emails[0].body' | \
  grep -oE '[0-9]{6}')

# Enter verification code
notte page observe --session-id "$SESSION_ID"
notte page fill --session-id "$SESSION_ID" "I1" "$CODE"
notte page click --session-id "$SESSION_ID" "B1"

# Cleanup
notte sessions stop --session-id "$SESSION_ID"
```

## User-Provided Vaults

Vaults store your own credentials for automated login to existing accounts.

### Creating Vaults

```bash
# Create vault
notte vaults create --name "Work Accounts"
```

### Managing Vaults

```bash
# List vaults
notte vaults list

# With pagination and filters
notte vaults list --page 1 --page-size 20   # deleted vaults are already hidden

# Update vault name
notte vaults update --vault-id <vault-id> --name "Personal Accounts"

# Delete vault
notte vaults delete --vault-id <vault-id>
```

## Connecting Bitwarden (experimental)

Instead of copying credentials into a Notte vault, sessions can read logins from the user's Bitwarden Password Manager through Agent Access (`aac`, in alpha). The user connects once; each login fill of a session started with `--aac-vault` then asks Bitwarden for the page's login, and the user approves it in `aac listen`. Notte never stores a password.

Requirements on the machine with the vault: [aac v0.11.0](https://github.com/bitwarden/agent-access/releases/tag/v0.11.0) and the Bitwarden CLI (`bw`), logged in.

```bash
# Once: connect Bitwarden. This runs `aac listen --reusable-psk` in the terminal:
# unlock the vault with /unlock and approve login requests there. Quitting aac
# keeps the connection.
notte vaults connect --provider bitwarden

# Whenever sessions fill logins, keep the listener running (same token after restarts)
aac listen --reusable-psk

# In another terminal (or a script): start a session that uses it, open the login page,
# and fill with placeholders
SESSION_ID=$(notte sessions start --aac-vault -o json | jq -r '.session_id')
notte page goto --session-id "$SESSION_ID" "https://github.com/login"
notte page fill --session-id "$SESSION_ID" 'input[name=login]' --vault-field username
notte page fill --session-id "$SESSION_ID" 'input[name=password]' --vault-field password

# Delete the connection
notte vaults disconnect --provider bitwarden
```

To run the listener yourself (another terminal or machine), start `aac listen --reusable-psk`, copy the token it prints, and pass it in `AAC_TOKEN`. The command then returns at once:

```bash
export AAC_TOKEN=<token printed by aac listen --reusable-psk>
notte vaults connect --provider bitwarden
```

> **Security note:** the token pairs with your listener until the first fill, which replaces it with Notte's aac device; every login request still needs your approval. Pass it in `AAC_TOKEN` rather than `--token`: a flag value lands in `argv`, where `ps` can read it while the command runs. Use a machine and shell you control, not a shared host.

- Only the reusable PSK token works (`<64 hex>_<64 hex>`): a pairing code from `/pair` pairs once.
- Each request must be approved within 30 seconds. If Bitwarden does not answer, the session still tries its Notte vault; the fill fails if neither supplies a login. `[a]` approves that site for 10 minutes; restarting aac clears those approvals.
- The fill asks Bitwarden first, then the session's Notte vault (`--vault-id`), if it has one.
- Values Bitwarden filled stay masked in screenshots and observations.

## Credential Management

### Adding Credentials

Store credentials for specific URLs:

```bash

# Add credentials email
notte vaults credentials add \
  --vault-id <vault-id> \
  --url "https://example.com" \
  --email "user@example.com" \
  --password "$MYSITE_PASSWORD"

# With username (for sites that use username instead of email)
notte vaults credentials add \
  --vault-id <vault-id> \
  --url "https://example.com" \
  --username "myusername" \
  --password "$MYSITE_PASSWORD"

# With MFA secret for TOTP
notte vaults credentials add \
  --vault-id <vault-id> \
  --url "https://example.com" \
  --email "user@example.com" \
  --password "$MYSITE_PASSWORD" \
  --mfa-secret "EXAMPLEMFASECRET"   # placeholder — replace with your real base32 TOTP seed
```

> **Security note:** `--password` and `--mfa-secret` have no stdin or file-based
> alternative, so whatever you pass lands in `argv`, where `ps` can read it.
> Expanding from an environment variable (as shown above) keeps the literal
> secret out of your **shell history** and out of committed files, but the shell
> expands it before `exec`, so it does **not** hide the value from `ps`. Add each
> credential to the vault **once**, from a machine and shell you control, then
> rely on the vault and `--vault-field` so the secret never crosses `argv`
> again. Avoid running these commands on shared or multi-tenant hosts.

### Listing Credentials

```bash
notte vaults credentials list --vault-id <vault-id>
```

Note: Passwords are not returned in list output for security.

### Getting Credentials for a URL

```bash
notte vaults credentials get --vault-id <vault-id> --url "https://example.com"
```

Returns credentials matching the URL.

### Deleting Credentials

```bash
notte vaults credentials delete --vault-id <vault-id> --url "https://example.com"
```

## MFA/TOTP Support

When you add an `--mfa-secret`, Notte can automatically generate TOTP codes:

```bash
# Add credentials with MFA secret
notte vaults credentials add \
  --vault-id <vault-id> \
  --url "https://secure.example.com" \
  --email "user@example.com" \
  --password "$SECURE_EXAMPLE_PASSWORD" \
  --mfa-secret "EXAMPLEMFASECRET"   # placeholder — replace with your real base32 TOTP seed

# During automation, TOTP codes are generated automatically
# when the site requests 2FA
```

The MFA secret is the base32-encoded key shown when setting up authenticator apps (usually displayed as a QR code or "manual entry" key).

## Named Vault Fields

Credentials do **not** auto-fill on navigation. Attaching a vault to a session
(`notte sessions start --vault-id <vault-id>`) enables credential substitution.
Pass one of these names to `notte page fill --vault-field`; the CLI maps it to
the placeholder that Notte replaces before the keystrokes reach the page.

| Credential | `--vault-field` value |
|------------|-----------------------|
| email      | `email`               |
| username   | `username`            |
| password   | `password`            |
| MFA code   | `mfa`                 |
| Card number | `card_number` |
| Cardholder name | `card_holder_name` |
| Card expiration | `card_expiration` |
| Card CVV/CVC | `card_cvv` |

The field name must be exact. Supplying both a literal value and `--vault-field`
is an error. This interface keeps both the implementation-specific sentinel and
the real secret out of your scripts, logs, and shell history.

## Authentication Patterns

### When to Use Personas

Use personas when you need:
- **New accounts**: Testing signup flows
- **Disposable identities**: One-time verifications
- **Email/SMS verification**: Need to receive codes
- **Testing**: Creating accounts for test scenarios

```bash
# Signup flow testing
notte personas create --create-vault
# → Use generated email/sms for signup
# → Check personas emails/sms for verification codes
```

### When to Use Vaults

Use vaults when you need:
- **Existing accounts**: Login to your accounts
- **Persistent credentials**: Same credentials across sessions
- **MFA automation**: Auto-generate TOTP codes

```bash
# One-time setup: store the credential (values expanded from env vars)
notte vaults credentials add --vault-id <vault-id> \
  --url "https://dashboard.example.com" \
  --email "$DASHBOARD_EMAIL" \
  --password "$DASHBOARD_PASSWORD" \
  --mfa-secret "$DASHBOARD_MFA_SECRET"

# Then attach the vault to the session and fill by credential field name.
# Notte substitutes the real credential before the keystrokes reach the page,
# so the script contains neither the sentinel nor the secret.
SESSION_ID=$(notte sessions start --vault-id <vault-id> -o json | jq -r '.session_id')
notte page goto --session-id "$SESSION_ID" "https://dashboard.example.com/login"
notte page fill --session-id "$SESSION_ID" "input[name='email']" --vault-field email
notte page fill --session-id "$SESSION_ID" "input[name='password']" --vault-field password
notte page fill --session-id "$SESSION_ID" "input[name='otp']" --vault-field mfa # TOTP generated from the stored seed
```

### Combined Pattern

Use both for complex flows:

```bash
# Create persona for new account testing
notte personas create --create-vault

# The persona's vault is linked and can store credentials
# created during the signup process

# After signup completes, credentials are saved to the
# persona's vault for subsequent logins
```

## Security Considerations

### Credential Storage

- Credentials are encrypted at rest
- API key controls access to your vaults
- MFA secrets enable automatic TOTP but require secure storage

### Best Practices

1. **Use separate vaults** for different purposes:
   ```bash
   notte vaults create --name "Production"
   notte vaults create --name "Staging"
   notte vaults create --name "Testing"
   ```

2. **Don't share API keys** - each user should have their own

3. **Use personas for testing** - don't test with real credentials

4. **Rotate credentials** - update vault credentials when you change passwords

5. **Clean up test personas** - delete when no longer needed:
   ```bash
   notte personas delete --persona-id <persona-id>
   ```

## Complete Example: Authenticated Data Collection

```bash
#!/bin/bash
set -euo pipefail

# Setup: Create vault and add credentials (one-time, from a shell you control,
# with values expanded from environment variables - never typed inline)
# notte vaults create --name "Analytics Dashboard"
# notte vaults credentials add --vault-id <vault-id> \
#   --url "https://analytics.example.com" \
#   --email "$ANALYTICS_EMAIL" \
#   --password "$ANALYTICS_PASSWORD" \
#   --mfa-secret "$ANALYTICS_MFA_SECRET"

VAULT_ID="vault_abc123"

# Start the session with the vault attached so named credential fills resolve.
SESSION_ID=$(notte sessions start --vault-id "$VAULT_ID" -o json | jq -r '.session_id')

# Navigate to login and fill by vault field, not with sentinels or real values
notte page goto --session-id "$SESSION_ID" "https://analytics.example.com/login"
notte page fill --session-id "$SESSION_ID" "input[name='email']" --vault-field email
notte page fill --session-id "$SESSION_ID" "input[name='password']" --vault-field password
notte page click --session-id "$SESSION_ID" "button[type='submit']"

# If the site prompts for MFA, request it by field name. The TOTP is generated
# from the seed stored in the vault.
notte page wait --session-id "$SESSION_ID" 2000
notte page fill --session-id "$SESSION_ID" "input[name='otp']" --vault-field mfa 2>/dev/null || true

# Now logged in, collect data
notte page goto --session-id "$SESSION_ID" "https://analytics.example.com/reports/weekly"
REPORT=$(notte page scrape --session-id "$SESSION_ID" --instructions "Extract the weekly metrics summary")

# Save cookies for faster future logins
notte sessions cookies --session-id "$SESSION_ID" -o json > analytics_cookies.json

# Cleanup
notte sessions stop --session-id "$SESSION_ID"

echo "Report collected: $REPORT"
```
