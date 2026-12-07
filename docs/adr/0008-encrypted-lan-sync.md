# 8. Encrypted LAN Sync with `pointycastle`

## Status
Accepted

## Context
Live Sync sent the whole database as plain JSON over `ws://`, and the QR token or 6-digit PIN went in the URL. Anyone on the same Wi-Fi or hotspot could read every account, balance and transaction, and the PIN. The existing `crypto` package only hashes; it has no cipher.

## Decision
1. **New dependency: `pointycastle`** (pure-Dart, maintained by the Bouncy Castle project, widely used in Flutter apps). It is a local library: no native code, no network calls, no telemetry, so it fits the offline-only rule in AGENTS.md. It supplies AES-256-GCM and PBKDF2-HMAC-SHA256.
2. **Key derivation**: The client picks a random 16-byte salt per connection. Both devices derive the session key as PBKDF2-HMAC-SHA256(secret, salt, 100,000 rounds), where the secret is the QR session token or the PIN. The secret itself is never sent.
3. **Handshake**: The client's first frame is `{salt, box}`, where `box` is the `auth` message sealed with the derived key. The host tries the token key, then the PIN key. A peer whose box does not open is closed with `policyViolation` and counts toward the 3-attempt limit.
4. **Messages**: Every later frame in both directions is `base64(nonce || ciphertext || tag)` under AES-256-GCM. A frame that fails authentication ends the connection, so a wrong-key peer can neither read nor inject.

## Consequences
- Captured sync traffic shows only a salt and ciphertext, for QR and PIN pairing.
- Older app versions cannot sync with this version.
- A 6-digit PIN has 1M values, so an attacker who records a PIN handshake can still brute-force the PIN offline (each guess costs 100,000 PBKDF2 rounds). QR pairing uses a 256-bit token and does not have this limit. A PAKE would remove it if that ever matters.
