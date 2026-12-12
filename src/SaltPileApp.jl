"""
    SaltPileApp

いろいろな形の板に塩を振りかけて「塩山」ができる様子を見るデスクトップアプリ。

- 理論：塩山の高さ ＝ tanθ × （ふちまでの距離）
- シミュレーション：塩粒を 1 粒ずつ落とし，傾きが安息角を超える向きへ転がす（雪崩モデル）

開発中は `julia --project -e 'using SaltPileApp; SaltPileApp.run()'`，
実行ファイルでは `julia_main()` が入口になる。
"""
module SaltPileApp

using GLMakie
using Random, LinearAlgebra, Printf

export run

# ============================================================
# 1. 幾何（ノートブック saltpile.ipynb と同じ）
# ============================================================

const Pt = Tuple{Float64,Float64}

# 点 p と線分 ab の距離と，射影のパラメータ t ∈ [0,1]
function segdist(p, a, b)
    ab = b .- a
    t = clamp(dot(p .- a, ab) / dot(ab, ab), 0.0, 1.0)
    q = a .+ t .* ab
    return norm(p .- q), t
end

# 点 p が多角形 poly の内部にあるか（レイキャスト法）
function inpolygon(p, poly)
    x, y = p
    inside = false
    n = length(poly)
    for i in 1:n
        (x1, y1) = poly[i]
        (x2, y2) = poly[mod1(i + 1, n)]
        if (y1 > y) != (y2 > y)
            xc = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            xc > x && (inside = !inside)
        end
    end
    return inside
end

# 点 p から多角形の境界までの距離
function boundarydist(p, poly)
    n = length(poly)
    best = Inf
    for i in 1:n
        d, _ = segdist(p, poly[i], poly[mod1(i + 1, n)])
        best = min(best, d)
    end
    return best
end

# ============================================================
# 2. 図形
# ============================================================

regular(n; r = 0.95, rot = π / 2) = Pt[(r * cos(rot + 2π * j / n), r * sin(rot + 2π * j / n)) for j in 0:n-1]

const FREEDRAW = "自由に描く（クリック）"

const SHAPES = Pair{String,Vector{Pt}}[
    "正方形"               => Pt[(-0.8, -0.8), (0.8, -0.8), (0.8, 0.8), (-0.8, 0.8)],
    "長方形（2:1）"        => Pt[(-1.0, -0.5), (1.0, -0.5), (1.0, 0.5), (-1.0, 0.5)],
    "直角三角形（3:4:5）"  => Pt[(-0.8, -0.6), (0.8, -0.6), (-0.8, 0.6)],
    "正三角形"             => regular(3; r = 1.0),
    "ひし形"               => Pt[(0.0, -0.95), (0.6, 0.0), (0.0, 0.95), (-0.6, 0.0)],
    "正六角形"             => regular(6; r = 0.95, rot = 0.0),
    "L字形"                => Pt[(-0.9, -0.9), (0.9, -0.9), (0.9, 0.0), (0.0, 0.0), (0.0, 0.9), (-0.9, 0.9)],
    "凹字形"               => Pt[(-1.0, -0.7), (1.0, -0.7), (1.0, 0.7), (0.4, 0.7), (0.4, 0.0), (-0.4, 0.0), (-0.4, 0.7), (-1.0, 0.7)],
    "星形"                 => Pt[(cos(π / 2 + j * π / 5) * (iseven(j) ? 1.0 : 0.45),
                                  sin(π / 2 + j * π / 5) * (iseven(j) ? 1.0 : 0.45)) for j in 0:9],
    "円"                   => regular(120; r = 0.95),
    "楕円"                 => Pt[(1.0 * cos(t), 0.6 * sin(t)) for t in range(0, 2π, length = 121)[1:end-1]],
    FREEDRAW               => Pt[],
]

const MODES = ["全体にまんべんなく振りかける", "中心（頂上の位置）に注ぐ", "クリックした点に注ぐ"]

# ============================================================
# 3. 板（格子）と理論の山
# ============================================================

struct Board
    poly::Vector{Pt}
    h::Float64                  # 1 マスの大きさ
    xs::Vector{Float64}         # マスの中心の x 座標（i 方向）
    ys::Vector{Float64}         # マスの中心の y 座標（j 方向）
    mask::BitMatrix             # mask[j,i]：板の上のマス（外周 1 マスは必ず「穴」）
    show::BitMatrix             # 描画するマス（板＋そのすぐ外側の穴）
    T::Matrix{Float64}          # 理論の高さ tanθ・d（実際の長さ，描画しないマスは NaN）
    cells::Vector{Tuple{Int,Int}}
    peak::Tuple{Int,Int}        # 理論の山の頂上のマス
end

function makeboard(poly::Vector{Pt}, N::Int, k::Float64)
    x0, x1 = extrema(first.(poly))
    y0, y1 = extrema(last.(poly))
    h = max(x1 - x0, y1 - y0) / N
    nx = max(1, ceil(Int, (x1 - x0) / h))
    ny = max(1, ceil(Int, (y1 - y0) / h))
    xs = [x0 + (i - 1.5) * h for i in 1:nx+2]
    ys = [y0 + (j - 1.5) * h for j in 1:ny+2]
    mask = falses(ny + 2, nx + 2)
    for i in 2:nx+1, j in 2:ny+1
        mask[j, i] = inpolygon((xs[i], ys[j]), poly)
    end
    show = copy(mask)
    for I in findall(mask), dj in -1:1, di in -1:1
        show[I[1]+dj, I[2]+di] = true
    end
    T = fill(NaN, size(mask))
    for I in findall(show)
        j, i = Tuple(I)
        # 穴のマスの中心は境界から 0.5 マス外側にあるので，その分を足す
        T[j, i] = mask[j, i] ? k * (boundarydist((xs[i], ys[j]), poly) + 0.5h) : 0.0
    end
    cells = Tuple.(findall(mask))
    peak = isempty(cells) ? (1, 1) : cells[argmax([T[c...] for c in cells])]
    return Board(poly, h, xs, ys, mask, show, T, cells, peak)
end

# ============================================================
# 4. 雪崩シミュレーション（高さはマス単位）
# ============================================================

const NB = ((1, 0, 1.0), (-1, 0, 1.0), (0, 1, 1.0), (0, -1, 1.0),
            (1, 1, √2), (1, -1, √2), (-1, 1, √2), (-1, -1, √2))

mutable struct Sim
    board::Board
    H::Matrix{Float64}
    k::Float64
    δ::Float64
    rng::Xoshiro
    dropped::Int
    spilled::Int
end

Sim(b::Board, k) = Sim(b, zeros(size(b.mask)), k, 0.25, Xoshiro(rand(UInt)), 0, 0)

# 1 粒を (j,i) に落とし，最も急な方向へ転がしてから積もらせる。こぼれたら false。
function drop!(H, mask, j, i, k, δ, rng)
    @inbounds while true
        mask[j, i] || return false
        best, bj, bi = 0.0, 0, 0
        for (dj, di, w) in NB
            s = (H[j, i] + δ - H[j+dj, i+di]) / w
            if s > k
                s += 1e-9 * rand(rng)
                if s > best
                    best, bj, bi = s, j + dj, i + di
                end
            end
        end
        if bj == 0
            H[j, i] += δ
            return true
        end
        j, i = bj, bi
    end
end

function sprinkle!(s::Sim, n::Int, mode::Int, pourcell)
    b = s.board
    isempty(b.cells) && return
    for _ in 1:n
        (j, i) = mode == 1 ? rand(s.rng, b.cells) : mode == 2 ? b.peak : pourcell
        s.dropped += 1
        drop!(s.H, b.mask, j, i, s.k, s.δ, s.rng) || (s.spilled += 1)
    end
end

# ============================================================
# 5. 画面
# ============================================================

function jpfont(bold::Bool)
    cands = bold ?
        ["/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc",
         "/System/Library/Fonts/Hiragino Sans GB.ttc",
         "C:/Windows/Fonts/YuGothB.ttc", "C:/Windows/Fonts/meiryob.ttc",
         "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"] :
        ["/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc",
         "/System/Library/Fonts/Hiragino Sans GB.ttc",
         "C:/Windows/Fonts/YuGothM.ttc", "C:/Windows/Fonts/meiryo.ttc", "C:/Windows/Fonts/msgothic.ttc",
         "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"]
    for f in cands
        isfile(f) && return f
    end
    return bold ? "TeX Gyre Heros Makie Bold" : "TeX Gyre Heros Makie"
end

mutable struct App
    fig; ax3; axtop; axsec
    shapemenu; modemenu; sliders; runbtn; resetbtn; undobtn; donebtn
    theorytoggle; difftoggle
    help::Observable{String}
    stats::Observable{String}
    poly::Vector{Pt}
    sim::Sim
    running::Bool
    drawing::Bool
    drawpts::Observable{Vector{Point2f}}
    pourcell::Tuple{Int,Int}
    pourmarker::Observable{Vector{Point2f}}
    Z3::Observable{Matrix{Float32}}
    Ztop::Observable{Matrix{Float32}}
    secsim::Observable{Vector{Point2f}}
    App() = new()
end

θval(app) = app.sliders.sliders[1].value[]
Nval(app) = app.sliders.sliders[2].value[]
speedval(app) = app.sliders.sliders[3].value[]

const HELP_NORMAL = "▶ を押すと塩を振りかけます。3D の図はドラッグで回転できます。"
const HELP_DRAW = "右上の図をクリックして多角形の頂点を順に打ち，「図形を確定」を押してください。"
const HELP_CLICK = "右上の図をクリックした点に塩を注ぎます。"

function setrunning!(app, r::Bool)
    app.running = r
    app.runbtn.label[] = r ? "■ 一時停止" : "▶ 振りかける"
end

function helptext(app)
    app.drawing && return HELP_DRAW
    app.modemenu.i_selected[] == 3 && return HELP_CLICK
    return HELP_NORMAL
end

function update_pourmarker!(app)
    b = app.sim.board
    mode = app.modemenu.i_selected[]
    c = mode == 2 ? b.peak : app.pourcell
    app.pourmarker[] = mode == 1 || app.drawing ? Point2f[] : [Point2f(b.xs[c[2]], b.ys[c[1]])]
end

# 新しい板を作って最初から
function reset!(app)
    setrunning!(app, false)
    app.drawing && return
    b = makeboard(app.poly, Nval(app), tand(θval(app)))
    app.sim = Sim(b, tand(θval(app)))
    app.pourcell = b.peak
    replot!(app)
end

function replot!(app)
    ax3, axtop, axsec = app.ax3, app.axtop, app.axsec
    empty!(ax3); empty!(axtop); empty!(axsec)
    b = app.sim.board
    nx, ny = length(b.xs), length(b.ys)
    T3 = Float32[b.T[j, i] for i in 1:nx, j in 1:ny]
    zmax = Float32(max(maximum(x for x in T3 if !isnan(x); init = 0f0), 1f-3))
    app.Z3 = Observable(fill(NaN32, nx, ny))
    app.Ztop = Observable(fill(NaN32, nx, ny))

    # 3D
    surface!(ax3, b.xs, b.ys, app.Z3; colormap = :thermal, colorrange = (0, zmax))
    wireframe!(ax3, b.xs, b.ys, T3; color = (:black, 0.35), linewidth = 0.6,
               visible = app.theorytoggle.active)
    poly3 = [Point3f(p[1], p[2], 0) for p in [b.poly; b.poly[1:1]]]
    lines!(ax3, poly3; color = :black, linewidth = 2)
    xl = (b.xs[1], b.xs[end]); yl = (b.ys[1], b.ys[end])
    limits!(ax3, xl..., yl..., 0, 1.05zmax)

    # 上から見た図
    heatmap!(axtop, b.xs, b.ys, app.Ztop; colormap = :thermal, colorrange = (0, zmax))
    lines!(axtop, [Point2f(p...) for p in [b.poly; b.poly[1:1]]]; color = :black, linewidth = 2)
    scatter!(axtop, app.pourmarker; marker = :xcross, color = :dodgerblue, markersize = 20,
             strokecolor = :white, strokewidth = 1)
    axtop.title = app.difftoggle.active[] ? "上から見た図（理論との差＝まだ盛れる分）" : "上から見た図（高さ）"

    # 断面
    jp = b.peak[1]
    lines!(axsec, b.xs, T3[:, jp]; color = :black, linewidth = 2)
    app.secsim = Observable(Point2f[])
    scatter!(axsec, app.secsim; color = :orangered, markersize = 7)
    axsec.title = @sprintf("頂上を通る断面 y = %.2f（線：理論　点：実験）", b.ys[jp])
    limits!(axsec, xl..., 0, 1.15zmax)

    update_pourmarker!(app)
    refresh!(app)
end

# シミュレーションの状態を図に反映する
function refresh!(app)
    s = app.sim; b = s.board; h = b.h
    Z3 = fill(NaN32, size(app.Z3[])); Zt = fill(NaN32, size(app.Ztop[]))
    diff = app.difftoggle.active[]
    @inbounds for i in axes(Z3, 1), j in axes(Z3, 2)
        b.show[j, i] || continue
        z = b.mask[j, i] ? s.H[j, i] * h : 0.0
        Z3[i, j] = z
        Zt[i, j] = diff ? b.T[j, i] - z : z
    end
    app.Z3[] = Z3; app.Ztop[] = Zt
    jp = b.peak[1]
    app.secsim[] = [Point2f(b.xs[i], s.H[jp, i] * h) for i in eachindex(b.xs) if b.mask[jp, i]]

    vsim = sum(s.H) * h^3
    vth = sum(b.T[c...] for c in b.cells; init = 0.0) * h^2
    hmax = maximum(s.H) * h
    tmax = isempty(b.cells) ? 0.0 : b.T[b.peak...]
    stuck = s.dropped - s.spilled
    app.stats[] = @sprintf("""
        落とした粒　%d
        　積もった　%d
        　こぼれた　%d （%.1f %%）

        山の体積　　%.4f
        理論の体積　%.4f
        充填率　　　%.1f %%

        頂上の高さ　%.3f （理論 %.3f）
        tanθ = %.3f""",
        s.dropped, stuck, s.spilled, s.dropped == 0 ? 0.0 : 100s.spilled / s.dropped,
        vsim, vth, vth == 0 ? 0.0 : 100vsim / vth, hmax, tmax, s.k)
end

# 自由に描くモード
function start_drawing!(app)
    setrunning!(app, false)
    app.drawing = true
    app.drawpts[] = Point2f[]
    empty!(app.ax3); empty!(app.axtop); empty!(app.axsec)
    closed = lift(p -> length(p) ≥ 3 ? [p; p[1:1]] : p, app.drawpts)
    lines!(app.axtop, closed; color = :black, linewidth = 2)
    scatter!(app.axtop, app.drawpts; color = :orangered, markersize = 10)
    app.axtop.title = "ここをクリックして頂点を打つ"
    app.axsec.title = ""
    app.stats[] = "頂点の数　$(length(app.drawpts[]))"
    app.help[] = helptext(app)
end

function finish_drawing!(app)
    pts = app.drawpts[]
    if length(pts) < 3
        app.help[] = "頂点を 3 つ以上打ってください。"
        return
    end
    poly = Pt[(Float64(p[1]), Float64(p[2])) for p in pts]
    b = makeboard(poly, Nval(app), tand(θval(app)))
    if isempty(b.cells)
        app.help[] = "図形が小さすぎます。描きなおしてください。"
        return
    end
    app.poly = poly
    app.drawing = false
    app.help[] = helptext(app)
    reset!(app)
end

function build_app()
    set_theme!(Theme(fonts = (; regular = jpfont(false), bold = jpfont(true)), fontsize = 15))
    app = App()
    app.running = false
    app.drawing = false
    app.poly = SHAPES[1][2]
    app.drawpts = Observable(Point2f[])
    app.pourmarker = Observable(Point2f[])
    app.help = Observable(HELP_NORMAL)
    app.stats = Observable("")

    fig = Figure(size = (1500, 900))
    app.fig = fig
    app.ax3 = Axis3(fig[1:2, 1]; aspect = :data, title = "塩山（ドラッグで回転）",
                    xlabel = "x", ylabel = "y", zlabel = "高さ", elevation = π / 6, azimuth = 1.3π,
                    protrusions = 30)
    app.axtop = Axis(fig[1, 2]; aspect = DataAspect(), title = "上から見た図",
                     limits = (-1.15, 1.15, -1.15, 1.15),
                     xrectzoom = false, yrectzoom = false, xzoomlock = true, yzoomlock = true,
                     xpanlock = true, ypanlock = true)
    app.axsec = Axis(fig[2, 2]; xlabel = "x", ylabel = "高さ", title = "断面")

    # 操作パネル
    ctrl = fig[1:2, 3] = GridLayout(; tellheight = false, valign = :top, rowgap = 10)
    Label(ctrl[1, 1], "塩山シミュレーター"; fontsize = 24, font = :bold, halign = :left)
    Label(ctrl[2, 1], "高さ ＝ tanθ × （ふちまでの距離）"; halign = :left, color = :gray30)
    Label(ctrl[3, 1], "板の形"; halign = :left, font = :bold)
    app.shapemenu = Menu(ctrl[4, 1]; options = first.(SHAPES), default = SHAPES[1][1], width = 320)
    Label(ctrl[5, 1], "振りかけ方"; halign = :left, font = :bold)
    app.modemenu = Menu(ctrl[6, 1]; options = MODES, default = MODES[1], width = 320)
    app.sliders = SliderGrid(ctrl[7, 1],
        (label = "安息角 θ", range = 5:1:70, format = x -> "$(x)°", startvalue = 45),
        (label = "格子の細かさ", range = 20:5:120, format = x -> "$(x) マス", startvalue = 50),
        (label = "速さ", range = [1, 3, 10, 30, 100, 300, 1000, 3000, 10000, 30000],
         format = x -> "$(x) 粒/コマ", startvalue = 1000);
        width = 320)
    btns = ctrl[8, 1] = GridLayout()
    app.runbtn = Button(btns[1, 1]; label = "▶ 振りかける", width = 150, buttoncolor = RGBf(0.85, 0.93, 1.0))
    app.resetbtn = Button(btns[1, 2]; label = "リセット", width = 150)
    tg = ctrl[9, 1] = GridLayout()
    app.theorytoggle = Toggle(tg[1, 1]; active = false)
    Label(tg[1, 2], "理論の山（網）を重ねる"; halign = :left)
    app.difftoggle = Toggle(tg[2, 1]; active = false)
    Label(tg[2, 2], "上の図に「理論との差」を表示"; halign = :left)
    dr = ctrl[10, 1] = GridLayout()
    app.undobtn = Button(dr[1, 1]; label = "描きなおす", width = 150)
    app.donebtn = Button(dr[1, 2]; label = "図形を確定", width = 150)
    Label(ctrl[11, 1], app.help; word_wrap = true, width = 320, halign = :left, justification = :left,
          color = :steelblue4)
    Label(ctrl[12, 1], app.stats; halign = :left, justification = :left, font = :regular)
    colsize!(fig.layout, 1, Relative(0.45))
    colsize!(fig.layout, 3, Fixed(340))

    # ---- イベント ----
    on(app.runbtn.clicks) do _
        app.drawing && return
        setrunning!(app, !app.running)
    end
    on(_ -> (app.drawing ? (app.drawpts[] = Point2f[]) : reset!(app)), app.resetbtn.clicks)
    on(app.undobtn.clicks) do _
        app.drawing ? (app.drawpts[] = Point2f[]; app.stats[] = "頂点の数　0") :
                      (app.shapemenu.i_selected[] = length(SHAPES))
    end
    on(_ -> app.drawing && finish_drawing!(app), app.donebtn.clicks)
    on(app.shapemenu.i_selected) do i
        if SHAPES[i][1] == FREEDRAW
            start_drawing!(app)
        else
            app.drawing = false
            app.poly = SHAPES[i][2]
            app.help[] = helptext(app)
            reset!(app)
        end
    end
    on(app.modemenu.i_selected) do _
        app.help[] = helptext(app)
        app.drawing || update_pourmarker!(app)
    end
    for k in 1:2
        on(_ -> reset!(app), app.sliders.sliders[k].value)
    end
    on(app.difftoggle.active) do d
        app.drawing && return
        app.axtop.title = d ? "上から見た図（理論との差＝まだ盛れる分）" : "上から見た図（高さ）"
        refresh!(app)
    end

    # 上から見た図のクリック
    on(events(app.axtop.scene).mousebutton; priority = 2) do ev
        (ev.button == Mouse.left && ev.action == Mouse.press) || return Consume(false)
        is_mouseinside(app.axtop.scene) || return Consume(false)
        p = mouseposition(app.axtop.scene)
        if app.drawing
            app.drawpts[] = [app.drawpts[]; Point2f(p[1], p[2])]
            app.stats[] = "頂点の数　$(length(app.drawpts[]))"
            return Consume(true)
        elseif app.modemenu.i_selected[] == 3
            b = app.sim.board
            i = round(Int, (p[1] - b.xs[1]) / b.h) + 1
            j = round(Int, (p[2] - b.ys[1]) / b.h) + 1
            if checkbounds(Bool, b.mask, j, i) && b.mask[j, i]
                app.pourcell = (j, i)
                update_pourmarker!(app)
            end
            return Consume(true)
        end
        return Consume(false)
    end

    # 毎コマ：塩を振りかけて描き直す
    on(events(fig).tick) do _
        (app.running && !app.drawing) || return
        sprinkle!(app.sim, speedval(app), app.modemenu.i_selected[], app.pourcell)
        refresh!(app)
    end

    reset!(app)
    return app
end

"""開発用：ウィンドウを開く（REPL はそのまま使える）"""
function run()
    GLMakie.activate!(title = "塩山シミュレーター", focus_on_show = true)
    app = build_app()
    display(app.fig)
    return app
end

"""実行ファイルの入口"""
function julia_main()::Cint
    try
        GLMakie.activate!(title = "塩山シミュレーター", focus_on_show = true)
        app = build_app()
        screen = display(app.fig)
        wait(screen)
    catch e
        Base.invokelatest(Base.display_error, e, catch_backtrace())
        return 1
    end
    return 0
end

end # module
