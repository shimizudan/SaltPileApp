# ビルド時に実行して，よく使う処理をあらかじめコンパイルしておくスクリプト
using SaltPileApp, GLMakie
const S = SaltPileApp
app = S.run()
for (shape, mode) in ((1, 1), (7, 2), (10, 3))
    app.shapemenu.i_selected[] = shape
    app.modemenu.i_selected[] = mode
    app.theorytoggle.active[] = !app.theorytoggle.active[]
    app.difftoggle.active[] = !app.difftoggle.active[]
    S.setrunning!(app, true)
    t = time(); while time() - t < 2; sleep(0.05); end
    S.setrunning!(app, false)
end
app.sliders.sliders[1].value[] = 30
app.shapemenu.i_selected[] = length(S.SHAPES)
app.drawpts[] = Point2f[(-0.9, -0.9), (0.9, -0.6), (0.2, 0.9)]
S.finish_drawing!(app)
S.sprinkle!(app.sim, 1000, 1, app.pourcell); S.refresh!(app)
GLMakie.closeall()
