# uCore Roadmap

**Now** is what we're committed to and actively prioritizing. **Later** is
exploration — the general direction we hope to go, not yet a commitment.

## Now

### Goal: A uCore image built for extensions

uCore publishes 27 image variants. That adds complexity to maintenance,
documentation, build systems, and testing. Instead, we want one image per
stream, with NVIDIA, ZFS, libvirt, and most other optional features moved to
[systemd-sysext](https://www.freedesktop.org/software/systemd/man/latest/systemd-sysext.html)
extensions. First we'll build a prototype that people can use and test, while
the current images stay as they are.

- **A temporary `preview` stream.** One small image based on `stable`.
- **Signed extensions** for that image, including NVIDIA and ZFS.
- **Matched updates and rollbacks**, so kernel modules in extensions always
  match the kernel the host boots.
- **Isolated publish testing** for the `preview` image and its extensions,
  without touching the release streams.
- **Migration tools** to move a host from a current image without losing
  features, including access to existing ZFS pools.

Our prototyping in [bos-sysexts](https://github.com/bsherman/bos-sysexts) builds
on ideas from [Frostyard](https://github.com/frostyard/snosi),
[Flatcar](https://www.flatcar.org/docs/latest/sys-ext/),
[fedora-sysexts](https://github.com/fedora-sysexts/fedora),
[Bluefin Server](https://docs.projectbluefin.io/server/sysexts/nvidia/), and
[ulab](https://github.com/HuntedRaven7/ulab).

## Later

- **Move the new image to the regular streams** once it and the migration paths
  are solid. `preview` hosts move to `stable`, and `preview` ends.
- **Retire the extra images**, with advance notice.
- **Full sandbox publication testing**
  ([#414](https://github.com/ublue-os/ucore/issues/414)) for all streams. This
  waits until there are fewer images to publish.

## Completed

### August 2026

- **Emergency CoreOS pin** ([#413](https://github.com/ublue-os/ucore/issues/413)) —
  documented in `just stream-info`: when a Fedora CoreOS release is known-bad,
  pin `IMAGE_VERSION` in that recipe so nightlies and PRs stay off it.
- **Verify checksums for CI dependencies** ([#367](https://github.com/ublue-os/ucore/issues/367)) —
  pin and checksum-verify the build tooling and signing keys the pipeline
  fetches at build time, the same way package manifests already are.

### September 2026

- **Launch [projectucore.org](https://projectucore.org/)** — the project now has
  a home for image selection, installation and operating guides, and
  announcements. The site has its own
  visual identity, while generated changelogs, SBOMs, and build provenance
  remain in the repository. GitHub Issues stay focused on actionable bugs and
  feature work; community questions and discussion go to the [Universal Blue
  Discord](https://discord.gg/pPyP5hvJ2) and [Discourse](https://universal-blue.discourse.group/).
