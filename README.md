# 塩山シミュレーター（Julia / GLMakie）

いろいろな形の板に塩を振りかけて「塩山」ができる様子を 3D で見るデスクトップアプリです。
理論編は [saltpile.ipynb](saltpile.ipynb) を参照してください。

![正方形の板にできる塩山](saltpile_square.gif)

## ダウンロード

**[塩山シミュレーター（macOS・Apple シリコン用）をダウンロード](https://github.com/shimizudan/SaltPileApp/releases/latest/download/SaltPileApp-macOS.zip)**（約 310MB，Julia 不要）

展開した `塩山シミュレーター.app` を右クリック →「開く」で起動します（署名が無いため初回のみ）。
リリースの一覧は [Releases](https://github.com/shimizudan/SaltPileApp/releases) にあります。
Intel Mac や Windows では，下の「実行ファイルを作る」の手順でビルドしてください。

- 理論：塩山の高さ ＝ tanθ ×（ふちまでの距離）
- シミュレーション：塩粒を 1 粒ずつ落とし，傾きが安息角を超える向きへ転がす（雪崩モデル）

## 画面と操作

| 部分 | 内容 |
|---|---|
| 左（3D） | 塩山。ドラッグで回転，スクロールで拡大。「理論の山（網）を重ねる」で理論の形を網で表示 |
| 右上 | 上から見た図。「理論との差」をオンにすると，まだ盛れる分が色で分かる |
| 右下 | 頂上を通る断面。線＝理論，点＝シミュレーション |
| 板の形 | 正方形・長方形・三角形・ひし形・正六角形・L字形・凹字形・星形・円・楕円・自由に描く |
| 振りかけ方 | 全体にまんべんなく／中心に注ぐ／クリックした点に注ぐ |
| スライダー | 安息角 θ，格子の細かさ，速さ（1コマに落とす粒の数。1 にすると 1 粒ずつ） |

自由に描く：「板の形」で「自由に描く（クリック）」を選び，右上の図をクリックして頂点を打ち，「図形を確定」。

## 開発中に動かす（Julia が必要）

```bash
cd SaltPileApp
julia --project -e 'using SaltPileApp; SaltPileApp.run(); wait(Condition())'
```

REPL からなら `julia --project` → `using SaltPileApp; app = SaltPileApp.run()`。

## 実行ファイルを作る

```bash
cd SaltPileApp
julia build.jl
```

- `dist/SaltPileApp/bin/SaltPileApp` … 実行ファイル（Julia の入っていない PC でも動く。フォルダごと配る）
- `dist/塩山シミュレーター.app` … macOS 用。ダブルクリックで起動

注意
- Mac 用は Mac で，Windows 用は Windows でビルドする（Windows では `dist\SaltPileApp\bin\SaltPileApp.exe`）。
- 他の Mac にコピーした .app は署名が無いので，初回は右クリック →「開く」で起動する。
  それでも開けないときは `xattr -dr com.apple.quarantine 塩山シミュレーター.app`。
- 日本語フォントは OS のもの（Mac：ヒラギノ，Windows：游ゴシック／メイリオ）を使う。

## ファイル

- `src/SaltPileApp.jl` … 計算（距離関数・雪崩モデル）と画面のすべて
- `precompile.jl` … ビルド時に代表的な操作を実行して，起動後の動作を速くする
- `build.jl` … PackageCompiler で実行ファイルと .app を作る
- `build_env/` … ビルド用の環境（PackageCompiler）
