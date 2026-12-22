# Offline test of page_language.R.  Rscript mock/run_mock_language.R
source("page_language.R")
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
x <- c(it = "Domani sera saremo a Milano per presentare il nuovo disco, vi aspettiamo tutti alle nove!",
  it = "L'allenamento dell'Inter in vista della partita di domenica: ecco le parole del mister ai nostri microfoni",
  it = "Buongiorno a tutti! Oggi una ricetta semplice ma buonissima, che potete preparare in pochi minuti",
  it = "New single out now! Il mio nuovo singolo è finalmente disponibile su tutte le piattaforme, non vedo l'ora",
  en = "Our new collection is finally here. Discover the story behind it and visit your nearest store today",
  en = "What a race! P2 for the team after a great battle with the leaders, see you in Monza",
  es = "Hoy celebramos con todos los aficionados el gol más bonito de la temporada, muchas gracias por estar",
  fr = "Nous sommes très heureux de vous présenter notre nouvelle collection dans les boutiques de Paris",
  pt = "Você não pode perder o show de hoje, uma noite muito especial com os nossos amigos do Brasil",
  de = "Wir freuen uns auf das Spiel und die Fans, heute ist ein besonderer Tag für den Verein")
r <- post_language(x); print(data.frame(want = names(x), got = r)); check(all(r == names(x)), "ten posts in six languages")
check(is.na(post_language("Forza ragazzi! https://a.it/il-di-che-per #di @il")), "links, tags and short posts do not count")
check(identical(post_language(c(NA, "", "Milano Roma Napoli Torino Palermo Genova Bologna Firenze Bari Catania Verona")), c(NA, NA, "unclear")), "missing text and names only")
p <- page_language(c(rep("a", 40), rep("b", 40), rep("c", 5)), c(rep(x[1:2], 20), rep(x[c(5, 6, 5, 1)], 10), x[1:5]))
check(identical(p$language, c("Italian", "other", "unknown")) && p$share_it[2] == .25, "Page rule: half of the posts, 20 at least")
t <- system.time(post_language(rep(x, 10000)))[["elapsed"]]; check(t < 60, paste("100,000 posts in", round(t, 1), "s"))
