# Original 6.0.0 overflow fix

For the optional **6.0.0-vdl1** build see the
[separate prerelease](https://github.com/jfbobier/mt6000-patches/releases/tag/exfat-fw4.8.4-vdl1)
and [VDL recovery instructions](../vdl/#recovery). That asset ends in
`.ko.patched` and requires a manual rename.

## Baseline files

Drop the compiled module here before publishing:

- `exfat-6.0.0.ko` — the debug-stripped module (you provide this from your build)
- `exfat-6.0.0.ko.sha256` — its checksum

Generate the checksum with:

```sh
sha256sum exfat-6.0.0.ko > exfat-6.0.0.ko.sha256
```

Expected value for the tested build:

```
edcf4b4a3dbc95f2c4fb4e02e95f97cf5b0cd72b1d2eb10e655a46b77aa28660  exfat-6.0.0.ko
```

**The file is named `exfat-6.0.0.ko` on purpose.** You must rename it to
`exfat.ko` yourself before installing — a deliberate step to make sure you've
read VERIFY.md and INSTALL.md first. Do not load it without verifying.
