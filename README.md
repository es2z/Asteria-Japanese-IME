# Asteria 日本語入力（es2z フォーク）

[aruiki/Asteria-Japanese-IME](https://github.com/aruiki/Asteria-Japanese-IME) を個人用に改造した版です。
GPU のメモリを使わない動かし方を設定画面で選べるようにし、入力中の予測を消せるようにしました。

Asteria そのものの説明は[本家の README](https://github.com/aruiki/Asteria-Japanese-IME#readme) をご覧ください。本家の公式な版ではないので、このフォークの不具合を本家に報告しないでください。

## 本家との違い

| 機能 | 場所 | 内容 |
| --- | --- | --- |
| AI モデルの切り替え | 設定 →「変換」→「AI モデル」 | 高精度（GPU）と軽量（CPU）を選ぶ。選ぶと変換エンジンが起動し直し、数秒で切り替わる |
| 入力中の予測のオン・オフ | 設定 →「変換」→「入力中の予測を出す」 | オフにすると、打っている途中の候補の窓を出さず、Tab も効かない。Space の変換は変わらない |
| 英数に切り替えても確定しない | 設定 →「入力」→「キー」 | オンにすると、かな・英数キーを押しても打っている文字を確定せず、英字とひらがなを切り替える。最初はオフ（本家と同じで、確定して日本語入力を切る） |
| コマンドでの切り替え | [`tools/Asteria.cmd`](tools/Asteria.cmd) | `Asteria cpu` と `Asteria gpu` で AI モデルを切り替える |

どちらの設定も、最初は本家と同じ動き（高精度・予測オン）です。

<img src="docs/images/fork-settings.png" alt="設定画面の「AI モデル」と「入力中の予測を出す」" width="600">

### AI モデルの選び方

| | 高精度（GPU） | 軽量（CPU） |
| --- | ---: | ---: |
| 使うモデル | genmai-310M + TinySwallow-1.5B | mitsume-v1-medium |
| 正解数（1127 問） | 1031 | 1004 |
| Space の待ち（中央値） | 125 ms | 62 ms |
| GPU のメモリ | 約 1.9 GB | 0 GB |

本家の開発者が RTX 3060 の PC で測った値です（[測り方と全結果](docs/verification/light-limits-20261218.md)）。

「思考時間」は高精度（GPU）のときだけ効きます。軽量（CPU）では変更できず、設定画面でも灰色になります。

## インストール

インストーラー（`Asteria-Setup.exe`）は作っていません。本家の版を入れてから、このフォークの MSI を上から入れます。

1. [本家の Asteria-Setup.exe](https://github.com/aruiki/Asteria-Japanese-IME/releases/latest) で Asteria を入れます。AI のモデルと CUDA の部品もここで入ります。
2. このリポジトリの [Actions の「Mozc (Windows)」](../../actions/workflows/mozc-windows.yml) で、成功した実行を開きます。
3. 下の「Artifacts」から `Asteria64.msi` をダウンロードします。GitHub へのサインインが必要です。
4. ZIP を展開し、中の `Asteria64.msi` を開きます。

- 「新しい版が入っている」と断られたら、「Asteria日本語入力」をアンインストールしてから MSI を入れてください。
- 設定・学習・ユーザー辞書は `%USERPROFILE%\AppData\LocalLow\Asteria` にあります。念のため、先にこのフォルダをコピーしておくと安心です。
- 本家の新しい版の通知から更新すると、このフォークの機能はなくなります。通知は、設定の「その他」で止められます。

## コマンド

`tools/Asteria.cmd` を PATH の通ったフォルダに置くと使えます。

| コマンド | 動き |
| --- | --- |
| `Asteria` | 今の状態を出し、切り替えるかを選ぶ |
| `Asteria cpu` | 軽量（CPU）に切り替える |
| `Asteria gpu` | 高精度（GPU）に切り替える |
| `Asteria status` | 今の状態と GPU のメモリの使用量を出す |

設定画面の「AI モデル」と同じ設定を変えるので、サインインし直しても続きます。

環境変数 `KOTORI_LM_DEVICE=cpu` があると、設定より優先されて GPU で動きません。`Asteria cpu` か `Asteria gpu` を実行すると、ユーザー環境変数にあるものは消えます。

## ビルド

`main` の `mozc/` 以下を変えて push すると、GitHub Actions が MSI のビルドとテストをします。PC に開発環境は要りません。

- Actions の手動実行は、本家の配布用リポジトリに公開する工程まで進むため、このフォークでは失敗します。
- 手元でビルドする手順は [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) にあります。

## 変更のしかた

このフォークの変更は [`mozc/patches/0004-fork-ai-model-and-tab.patch`](mozc/patches/0004-fork-ai-model-and-tab.patch) にまとめ、本家のパッチ（0001〜0003）には手を入れていません。

1. Mozc のソースを、`.github/workflows/mozc-windows.yml` の `MOZC_COMMIT` で取り出します。
2. 0001〜0003 を当ててコミットし、続けて 0004 を当てます。
3. ソースを直し、`git add -A` の後に `git diff --cached --binary` の結果で 0004 を置き換えます。

`mozc/tools/make_patches.sh` は 0004 の変更を 0002 に混ぜてしまうので、使わないでください。

本家の更新を取り込むときは、本家の `main` をマージし、0004 が当たるかを確かめます。設定の番号は、本家と重ならないように `config.proto` の 280 番から使っています。

## ライセンス

本家と同じ [AGPL-3.0](LICENSE) です。Mozc の部分は BSD-3-Clause のままです。同梱物のライセンスは [docs/licenses.md](docs/licenses.md) にあります。

元のソフトウェア: Copyright (C) 2026 aruiki, [stemstudio.jp](https://www.stemstudio.jp)。2026-12-27 から、このフォークで上の表の機能を変更しています。
