module wled/webui

go 1.26.0

require (
	github.com/tdewolff/minify/v2 v2.25.0
	github.com/tdewolff/parse/v2 v2.25.0
)

// Both are git submodules, so the build downloads nothing.
replace (
	github.com/tdewolff/minify/v2 => ./minify
	github.com/tdewolff/parse/v2 => ./parse
)
