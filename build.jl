# 実行ファイルを作る：  julia build.jl
#   dist/SaltPileApp/bin/SaltPileApp  … 実行ファイル本体（Julia 不要）
#   dist/塩山シミュレーター.app        … macOS ではダブルクリックで起動できるアプリ
using Pkg
Pkg.activate(joinpath(@__DIR__, "build_env"))
using PackageCompiler

const ROOT = @__DIR__
const DIST = joinpath(ROOT, "dist")
const OUT  = joinpath(DIST, "SaltPileApp")

create_app(ROOT, OUT;
    precompile_execution_file = joinpath(ROOT, "precompile.jl"),
    include_lazy_artifacts = true,
    force = true)

if Sys.isapple()
    app = joinpath(DIST, "塩山シミュレーター.app")
    rm(app; force = true, recursive = true)
    mkpath(joinpath(app, "Contents", "MacOS"))
    mkpath(joinpath(app, "Contents", "Resources"))
    cp(OUT, joinpath(app, "Contents", "Resources", "SaltPileApp"))
    launcher = joinpath(app, "Contents", "MacOS", "SaltPileApp")
    write(launcher, """
        #!/bin/bash
        DIR="\$(cd "\$(dirname "\$0")/../Resources/SaltPileApp" && pwd)"
        exec "\$DIR/bin/SaltPileApp" "\$@"
        """)
    chmod(launcher, 0o755)
    write(joinpath(app, "Contents", "Info.plist"), """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>CFBundleName</key><string>塩山シミュレーター</string>
          <key>CFBundleDisplayName</key><string>塩山シミュレーター</string>
          <key>CFBundleIdentifier</key><string>local.saltpile.app</string>
          <key>CFBundleVersion</key><string>0.1.0</string>
          <key>CFBundlePackageType</key><string>APPL</string>
          <key>CFBundleExecutable</key><string>SaltPileApp</string>
          <key>NSHighResolutionCapable</key><true/>
        </dict>
        </plist>
        """)
    println("macOS アプリ: ", app)
end
println("実行ファイル: ", joinpath(OUT, "bin", "SaltPileApp"))
