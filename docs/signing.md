# Signing PowerShell scripts

A guide in the order a person learns it, each part with commands to try **on a test machine** (a VM you can throw
away, or one whose trust stores and execution policy you will put back), then how the kit lives under `AllSigned`
and `kitx sign`. Everything below marked *as seen* was run on a Windows 11 test machine (PowerShell 7.7.1 from the
Store, Windows PowerShell 5.1.26100) on 2026-12-27; the parts marked *not run here* are written from Microsoft's
pages and say what to ask before trying them.

Commands that need an elevated prompt are marked **(elevated)** and kept apart. A machine's stores are changed by
an administrator; your own user's stores are not, except `CurrentUser\Root`, which asks in a window (see part 4).

## 1. What an execution policy is, and is not

The execution policy decides which **script files** PowerShell runs. Microsoft's own words
([about_Execution_Policies](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies)):
"The execution policy isn't a security boundary, it's defense in depth", and "users can easily bypass a policy by
typing the script contents at the command line". It is a seat belt against running a file by mistake, not a lock.

The scopes, strongest first: `MachinePolicy` and `UserPolicy` (Group Policy), `Process` (this session only:
`pwsh -ExecutionPolicy <p>` or `$env:PSExecutionPolicyPreference`), `CurrentUser`, `LocalMachine`. The first one
that isn't `Undefined` wins.

```powershell
Get-ExecutionPolicy -List          # every scope
Get-ExecutionPolicy                # the one in force
```

The ones that matter: `RemoteSigned` (Windows' default for clients since PowerShell 7 and on Server: local files
run, a file marked as downloaded must be signed) and `AllSigned` (every file must be signed by a publisher this
machine trusts). Beyond them, Windows Defender Application Control (WDAC, now App Control for Business) and
Constrained Language Mode are real controls: they decide what code may run at all, and under them
`Invoke-Expression` and `[scriptblock]::Create` are limited too. This guide stops at execution policies.

*As seen* (a test machine at `LocalMachine RemoteSigned`, every other scope `Undefined`), each run in a new
process with `pwsh -NoProfile -NonInteractive -ExecutionPolicy <p> -Command "& .\<file>"`:

| Policy | File | What happened |
|---|---|---|
| RemoteSigned | made here, unsigned | ran |
| RemoteSigned | unsigned, marked downloaded (`Zone.Identifier`, `ZoneId=3`) | `File ...\downloaded.ps1 cannot be loaded. The file ...\downloaded.ps1 is not digitally signed. You cannot run this script on the current system.` |
| RemoteSigned | the same after `Unblock-File` | ran |
| AllSigned | made here, unsigned | `File ...\local.ps1 cannot be loaded. The file ...\local.ps1 is not digitally signed. You cannot run this script on the current system.` |
| Bypass | downloaded, unsigned | ran |
| AllSigned | `Get-Content .\local.ps1 -Raw \| Invoke-Expression` | **ran**: the policy covers files, not text |

To try it, in a folder of your own:

```powershell
Set-Content .\local.ps1 'Write-Output "local ran"'
Set-Content .\downloaded.ps1 'Write-Output "downloaded ran"'
Set-Content .\downloaded.ps1 -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"   # as a browser marks it
pwsh -NoProfile -ExecutionPolicy RemoteSigned -Command '& .\downloaded.ps1'   # refused
pwsh -NoProfile -ExecutionPolicy AllSigned -Command '& .\local.ps1'           # refused
Unblock-File .\downloaded.ps1                                                  # the mark gone: it runs
```

## 2. A self-signed code-signing certificate (a test machine only)

```powershell
$c = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=signing guide test' `
    -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddDays(30)
Set-Content .\hello.ps1 'Write-Output "hello, signed"'
Set-AuthenticodeSignature .\hello.ps1 -Certificate $c -HashAlgorithm SHA256
Get-AuthenticodeSignature .\hello.ps1          # Status, StatusMessage, SignerCertificate
```

*As seen:* the certificate has the extended key usage `Code Signing` and its private key in the user's store.
`Set-AuthenticodeSignature` signs even though nothing trusts it yet and says so: `UnknownError: A certificate chain
processed, but terminated in a root certificate which is not trusted by the trust provider.` The signature is a
block of comment lines at the file's end (`# SIG # Begin signature block` ... `# SIG # End signature block`), after
one empty line. One letter changed in the signed file: `HashMismatch: The contents of file ...\hello-changed.ps1
might have been changed by an unauthorized user or process, because the hash of the file does not match the hash
stored in the digital signature.`

- **Over SSH by key, Windows can't make or use a key in your store:** `New-SelfSignedCertificate` failed with
  `CertEnroll::CX509Enrollment::_CreateRequest: Access denied. 0x80090010 (NTE_PERM)`. A key-based SSH logon has no
  password, so the user's protected key storage isn't open. Sign at the desktop (or over RDP), or over SSH with a
  password logon; both worked.
- Signing again replaces the old block (one block, seen).

## 3. Why the timestamp matters

A signature without a timestamp is good only while the certificate is: the day it ends, every file it signed
stops being trusted. A timestamp is a second signature, by a timestamp server, that says when the file was signed;
Windows then checks the certificate as of that time.

```powershell
Set-AuthenticodeSignature .\ts.ps1 -Certificate $c -HashAlgorithm SHA256 -TimestampServer 'http://timestamp.digicert.com'
(Get-AuthenticodeSignature .\ts.ps1).TimeStamperCertificate.Subject
```

*As seen*, with a real expiry rather than a moved clock: a certificate made to end three minutes later, trusted in
both stores, two files signed with it, one timestamped (DigiCert's server), one not. Before the end both were
`Valid` and both ran under `AllSigned`. Twenty seconds after the end:

| File | `Get-AuthenticodeSignature` | Under AllSigned |
|---|---|---|
| timestamped | `Valid: Signature verified.` | ran |
| no timestamp | `UnknownError: A required certificate is not within its validity period when verifying against the current system clock or the timestamp in the signed file.` | `File ...\nots.ps1 cannot be loaded. A required certificate is not within its validity period ...` |

Sign with a timestamp unless the machine has no way out to a timestamp server.

## 4. Trust: Trusted Root and Trusted Publishers

Two stores, two questions. **Trusted Root Certification Authorities:** is the chain good (does it end in a root
this machine trusts)? **Trusted Publishers:** may this publisher's code run without asking? A self-signed
certificate is its own root, so it goes in both.

```powershell
# (elevated) the machine's stores: no window asks
$s = [Security.Cryptography.X509Certificates.X509Store]::new('Root', 'LocalMachine'); $s.Open('ReadWrite'); $s.Add($c); $s.Close()
$s = [Security.Cryptography.X509Certificates.X509Store]::new('TrustedPublisher', 'LocalMachine'); $s.Open('ReadWrite'); $s.Add($c); $s.Close()
# the way back: the same with $s.Remove($c)
```

*As seen*, under `AllSigned`, running `hello.ps1`:

| Root | Publisher | What happened |
|---|---|---|
| no | no | `File ...\hello.ps1 cannot be loaded. A certificate chain processed, but terminated in a root certificate which is not trusted by the trust provider.` |
| yes | no | the question below; with `-NonInteractive`, where nobody can answer: `AuthorizationManager check failed.` |
| yes | no, answered `D` | `File ...\hello.ps1 cannot be loaded because you opted not to run this software now.` |
| yes | no, answered `R` | ran (once) |
| yes | yes | ran, no question |
| yes | yes, a byte changed | `File ...\hello-changed.ps1 cannot be loaded. The contents of file ... might have been changed ...` |

The question with neither store's answer is PowerShell's "untrusted publisher" prompt, whose choices are
`[V] Never run  [D] Do not run  [R] Run once  [A] Always run` (its words are on
[about_Signing](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_signing)).
`V` and `A` are remembered for that publisher: after `A` it isn't asked again.

What went wrong on the way:

- `Import-Certificate -CertStoreLocation Cert:\LocalMachine\TrustedPublisher` failed with `Access is denied.
  (0x80070005 (E_ACCESSDENIED))` in an elevated SSH session, and `Cert:\CurrentUser\TrustedPublisher` the same,
  while `Import-Certificate` into `LocalMachine\Root` worked. The .NET `X509Store` above and `certutil -addstore
  TrustedPublisher <file>` both worked. Use those.
- An import into `CurrentUser\Root` opens a "Security Warning" window to confirm; over SSH nobody sees it. Use the
  machine's store (elevated).

## 5. A private CA (a site's own)

The same two stores, filled by policy instead of by hand: a code-signing certificate issued by the site's own CA
(the extended key usage `codeSigning`, nothing else), the CA in every machine's Trusted Root, the signing
certificate in Trusted Publishers, both pushed by one Group Policy Object from the domain. In the Group Policy
Management Editor the stores are under *Computer Configuration > Policies > Windows Settings > Security Settings >
Public Key Policies* (*Trusted Root Certification Authorities*, *Trusted Publishers*); a GPO writes them into the
machine's registry (`HKLM\SOFTWARE\Policies\Microsoft\SystemCertificates\<store>\Certificates\<thumbprint>`), where
Windows reads them as part of each store. The execution policy itself can be set by the same or another GPO:
*Turn on Script Execution* ("Allow only signed scripts" is `AllSigned`), under *Windows Components > Windows
PowerShell* for 5.1; PowerShell 7 brings its own templates (`InstallPSCorePolicyDefinitions.ps1` in `$PSHOME`), and
[about_Group_Policy_Settings](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_group_policy_settings)
says where its settings appear.

Where the private key lives decides who can sign: one machine, one account, a key that never leaves it; anyone who
can use the key can make any script trusted on every machine of the domain. Say on a page who may sign what.

*Not run here* as a generic guide (no domain on the test machine). A site that has run it adds one line below, with
no value of its own.

## 6. At work: the company's PKI, or Azure's Artifact Signing

*Not run here.* Nothing in this part is done on a managed machine without the security team's yes.

- **The company's PKI:** a code-signing certificate from its CA, by its template and its process; its root is
  already trusted by the company's machines.
- **Azure Artifact Signing** (Microsoft's managed signing service; its docs live at
  [learn.microsoft.com/azure/artifact-signing](https://learn.microsoft.com/azure/artifact-signing/), named Trusted
  Signing before): the key never leaves Azure. Its certificates "are renewed daily and are valid for only 72 hours",
  so **a timestamp is required** (`http://timestamp.acs.microsoft.com`). Signing is by SignTool with its dlib:
  `signtool.exe sign /fd SHA256 /tr "http://timestamp.acs.microsoft.com" /td SHA256 /dlib "<bin>\x64\Azure.CodeSigning.Dlib.dll" /dmdf "<path>\metadata.json" <file>`,
  where `metadata.json` names `Endpoint`, `CodeSigningAccountName` and `CertificateProfileName`; its docs also list
  a PowerShell module on the Gallery, `ArtifactSigning`, for Authenticode.
- **Trust by Intune:** Intune's trusted-certificate profile fills the root and intermediate stores, not Trusted
  Publishers; that store is a custom (OMA-URI) setting of the
  [RootCATrustedCertificates CSP](https://learn.microsoft.com/windows/client-management/mdm/rootcacertificates-csp):
  `./Device/Vendor/MSFT/RootCATrustedCertificates/TrustedPublisher/<SHA-1 thumbprint>/EncodedCertificate`, the value
  the certificate in Base64 with no line breaks.

Questions for the security team before touching a managed machine's stores or policy: which certificate (and whose
key) may sign scripts for these machines? Is the execution policy set by Group Policy or Intune here (then your own
change does nothing, `Get-ExecutionPolicy -List` shows `MachinePolicy`)? Is App Control (WDAC) or Constrained
Language Mode on? May a personal profile be signed by a work certificate, or should it stay unsigned under
`RemoteSigned`? Who adds a publisher to Trusted Publishers, and how is one taken out?

## 7. Signing on Linux (or in CI)

**It holds.** `osslsigncode` signs PowerShell scripts, and Windows accepts the result.

```sh
osslsigncode sign -certs signing.crt -key signing.key -h sha256 -ts http://timestamp.digicert.com \
    -in script.ps1 -out script.signed.ps1
osslsigncode verify -CAfile ca.crt -TSA-CAfile /etc/ssl/certs/ca-certificates.crt -in script.signed.ps1
```

*As seen* (2026-12-27): osslsigncode 2.13 (Ubuntu 26.04's package, OpenSSL 3.5) signed four `.ps1` files with a
throwaway CA's code-signing certificate (`extendedKeyUsage = critical, codeSigning`): LF line ends, CRLF, UTF-8 with
a BOM and a non-ASCII letter, and one with a DigiCert timestamp. On the Windows test machine, with the throwaway
CA in Trusted Root, `Get-AuthenticodeSignature` said `Valid` for all four, in PowerShell 7.7.1 and in Windows
PowerShell 5.1; with the signing certificate in Trusted Publishers too, all four ran under `AllSigned` in both; one
letter changed: `HashMismatch` and refused. Before the CA was trusted: `UnknownError: A certificate chain could not
be built to a trusted root authority.` osslsigncode adds the block after one empty line, as Windows does; on an LF
file that empty line is CRLF (`\n\r\n# SIG # Begin ...`), which Windows doesn't mind.

The key stays on the machine that signs; the signed files go to Windows like any other.

## How the kit lives under AllSigned

A signature covers a whole file, so three things follow, and the kit's `sign = true` (in `[data.kit]`,
[install.md](install.md)) handles each.

- **The kit's own files.** chezmoi writes them unsigned into `~/.local/share/wiscokit/ps/` (`kit.ps1`, `fzf.ps1`,
  `keys.generated.ps1`). `kitx sign` copies each to `~/.local/share/wiscokit/ps-signed/` and signs the copy, only when
  its source's hash changed since (a manifest beside the copies, `manifest.json`). With `sign = true` the profile's
  line loads `ps-signed/kit.ps1`, which loads its neighbours from the same folder. chezmoi never sees a signature.
- **The tools' init code** (Starship's, zoxide's, atuin's) is kept in `~/.cache/wiscokit/` as files made at a
  shell's start. `AllSigned` refuses those files (unsigned), so with `sign = true` the kit runs their text as a script
  block, which `AllSigned` allows: the same as the tools' own `Invoke-Expression (& <tool> init powershell)`. That is
  part 1's limit seen from the other side: the policy covers files, not text.
- **The profile** is a shared file and must be signed whole: `kitx sign --profile` says first whose blocks it vouches
  for, then signs (`--yes` skips its question). Any later edit by any tool breaks the signature and PowerShell then
  refuses the whole profile (the kit's line with it). The kit's own profile script takes a signature off before it
  edits and says the profile needs signing again. This is the honest cost of `AllSigned` on a shared profile.
- **A site's `site.d/*.ps1`** are the site's to sign: with `sign = true` an unsigned one is skipped with a line
  (`wiscokit: skip site.d/50-walk.ps1: no valid signature (sign = true)`), never loaded.

### Using it

On a machine with exactly one code-signing certificate with a private key in your store (`--thumbprint <t>` names
one when there are more), its CA in Trusted Root and itself in Trusted Publishers:

```powershell
# in [data.kit] of ~/.config/chezmoi/chezmoi.toml:  sign = true
chezmoi apply                    # the profile's line now loads ps-signed/kit.ps1
kitx sign --dry                  # would sign fzf.ps1 (no signed copy) ...
kitx sign                        # signed fzf.ps1, keys.generated.ps1, kit.ps1; again: nothing to sign
kitx sign --profile              # names each block it vouches for, asks, signs pwsh's and 5.1's profiles
kitx sign --check                # exit 1 and a line per stale, unsigned or broken file
kitx doctor                      # rows policy, sign, signed pwsh profile, signed powershell.exe profile
```

After each `chezmoi apply` that changed a kit file, `kitx sign` again (`kitx doctor` and `kitx sign --check` say
which). `kitx sign --timestamp <url>` adds a timestamp (part 3); without it the copies are re-signed at the next
change anyway, but a profile signed without one stops loading the day the certificate ends.

### As seen under AllSigned (2026-12-27, the test machine)

- **PowerShell itself asks first.** With `-ExecutionPolicy AllSigned`, PSReadLine's own files and
  `Microsoft.PowerShell.Security`'s type data are signed by Microsoft, and Microsoft wasn't a trusted publisher on the
  test machine: an interactive pwsh asks the untrusted-publisher question at its start (a non-interactive one says
  `Errors occurred while loading the format data file: ...PSReadLine.format.ps1xml ... AuthorizationManager check
  failed.`). Answering `A` once settles it; the test trusted the three Microsoft certificates that signed those files
  instead (as `A` would), and took them out after.
- **sign off:** the profile refused: `.: File ...\Documents\PowerShell\profile.ps1 cannot be loaded. The file ... is
  not digitally signed.` The shell starts with nothing of the kit.
- **sign on, the copies signed, the profile not:** the same refusal: the profile is the first file.
- **Everything signed:** the shell starts with no error; zoxide's `z`, the kit's keys (`Ctrl+Spacebar`), `kitx`
  and Starship's prompt are there. Windows PowerShell 5.1's profile (the kit's two comment lines) signed too: 5.1
  starts with no error.
- **Another tool appends one line to the signed profile:** refused again (`... is not digitally signed`: text after
  the signature block hides it from Windows). `kitx sign --check`: `...profile.ps1: changed after it was signed
  (kitx sign --profile)`.
- **A kit file changed by an apply:** `kitx sign --check`: `fzf.ps1: its source changed since it was signed (kitx
  sign)`; the shell still loads the older signed copy until `kitx sign`.
- **site.d under AllSigned:** `Get-AuthenticodeSignature` itself can't load there while Microsoft's certificate for
  `Security.types.ps1xml` isn't trusted; the kit then leaves the check to PowerShell, which refuses an unsigned part
  anyway.
- **Start time** (median of five, the same 2-core VM, PowerShell from the Store): a whole interactive pwsh start with
  `sign = true` took 2825 ms under `AllSigned` against 2392 ms under `RemoteSigned` (Windows checks each signed file
  it loads). What the kit adds, by `kitx doctor` under `RemoteSigned`: 752 ms with `sign = true`, 747 ms without.

### The way back

```powershell
# in [data.kit]: sign = false (or the line out), then:
chezmoi apply                                         # the line loads ps/kit.ps1 again; a signature on the profile is taken off
Remove-Item -Recurse ~/.local/share/wiscokit/ps-signed
```

A signature on Windows PowerShell 5.1's profile stays (its two lines don't change): take it off with
`Import-Module <the kit>/tools/kitx/Block.psm1; Remove-KitSignature -Path <that profile>`, or leave it.

## Where a site has run this

A site that has run part 5 or 6 for real adds a line here (what held, no value of its own).

- **Part 5, one site, 2026-12-27:** a code-signing certificate from the site's own CA (RSA 3072, `codeSigning`
  only, two years), its key on one Linux machine only, scripts signed there by `osslsigncode` 2.13 (part 7) with a
  timestamp: `Valid` on Windows 11 (5.1 and 7) and Windows Server 2025 (5.1). The two stores filled by a script
  of the site's own (the CA into Root, the certificate into Trusted Publishers, .NET's store classes) on a machine
  in no domain and on a domain member: under `AllSigned` a signed script ran with no prompt, a changed one was
  refused (`HashMismatch`), an unsigned one too (`NotSigned`), and with the CA taken out again the chain was
  refused. Held. **The GPO itself was not run** there (the owner's call: later), so the policy half of part 5 is
  still as written, not proved.
