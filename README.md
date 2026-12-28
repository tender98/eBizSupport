# eBizSupport

**[최신 버전 다운로드 / Download the latest version](../../releases/latest/download/eBizSupport.exe)**
(Windows x64)

This is the complete source of eBizSupport, a one-time remote support program of eBizTown for
Windows x64. It is a modified version of [RustDesk](https://github.com/rustdesk/rustdesk) 1.5.5
(modified in 2026) and licensed under the AGPL-3.0, see `LICENCE`. It is not an official version of
RustDesk.

이 저장소는 eBizSupport를 만드는 데 쓴 전체 소스입니다. RustDesk 1.5.5를 (주)이비즈타운이 수정한
것이며 AGPL-3.0에 따라 배포됩니다.

## Build

You need Windows, PowerShell 7, Visual Studio 2022 or 2026 with "Desktop development with C++", git,
Python 3 and Bandizip.

**You also need a server of your own.** The address, port and public key of our server are not part of
this source. The program that eBizTown gives away is built from exactly this source, with the values
of the server of eBizTown. The build stops if you leave them out.

1. Set up a [RustDesk server](https://github.com/rustdesk/rustdesk-server). eBizSupport uses only
   its relay server `hbbr`.
2. Take the address of the server, the TCP port of `hbbr` (see the documentation of the RustDesk
   server) and the content of its `id_ed25519.pub`. Never use or share
   `id_ed25519`, which is the private key.
3. Build with these three values:

```powershell
.\ebiz\setup-tools.ps1      # once: downloads the pinned tools into C:\ebiz-build
.\ebiz\build-support.ps1 -Server 'rustdesk.example.com' -Port '<port of hbbr>' -PublicKey '<content of id_ed25519.pub>'
```

The program is written to `C:\ebiz-build\dist`. It connects to an agent's program that uses the same
server and the one-time code of `src/support/`. That program is not part of this source.

**직접 빌드하려면 자기 서버가 필요합니다.** 이비즈타운 서버의 주소, 포트, 공개키는 이 소스에
들어 있지 않습니다. 이비즈타운이 배포하는 프로그램은 이 소스에 이비즈타운 서버의 값을 넣어 빌드한 것입니다.
위 명령의 `-Server`에 자기 서버의 주소를, `-Port`에 `hbbr`의 포트를, `-PublicKey`에 그 서버의 `id_ed25519.pub` 내용을 넣으세요.
값을 넣지 않으면 빌드가 중단됩니다. 비밀키인 `id_ed25519`는 넣거나 공유하지 마세요.

The program is built with the Cargo feature `support`, and cannot be built without it. The version
is made of the one in `Cargo.toml` and the number in `ebiz\build-number.txt`.

## What was changed

- `src/support/`: the connection with a one-time code
- `flutter/lib/desktop/pages/support_page.dart`: the window
- `flutter/lib/desktop/widgets/support_about.dart`: the license notice. It must stay, but if you
  give away a changed version, set `kSupportSourceUrl` to the address of your source.
- `src/branding.rs`: the name and the features that are turned off
- `ebiz/`: the build scripts
