# Security Policy

## Supported Versions

| Version | Supported          |
|---------|--------------------|
| 1.0.1   | ✅ Fully supported |

## Reporting a Vulnerability

We take security seriously. If you discover a security vulnerability in
kali-maintenance, please follow these steps:

1. **Do NOT** open a public GitHub issue
2. Email the maintainers at **pentester.walid@gmail.com**
3. Include a detailed description of the vulnerability
4. Include steps to reproduce, affected versions, and potential impact
5. If possible, include a proof of concept or suggested fix

### Response Timeline

- **24 hours**: Acknowledgment of receipt
- **7 days**: Initial assessment and severity classification
- **30 days**: Fix released or detailed remediation plan

### What to Expect

- We will confirm receipt within 24 hours
- We will provide an estimated timeline for a fix
- We will credit you in the release notes (if desired)
- We will notify you when the fix is released

## Scope

The following are considered in scope:
- The main script (`src/kali-maintenance.sh`)
- Configuration parsing and validation
- Environment variable handling
- Remote update mechanism
- systemd service hardening

## Out of Scope

- Third-party tools called by the script (apt, pip, rustup, etc.)
- The Linux kernel itself

## Preferred Encryption

PGP key fingerprint: `0000 0000 0000 0000 0000  0000 0000 0000 0000 0000`

## Hall of Fame

We thank the following researchers for responsible disclosures:
- (none yet — be the first!)
