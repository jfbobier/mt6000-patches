# prebuilt/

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
