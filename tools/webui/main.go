// Minifies one file from stdin to stdout: webui html|css|js
//
// Links only the HTML, CSS and JavaScript minifiers, not the project's own
// command-line tool, which needs more third-party modules.
package main

import (
	"fmt"
	"os"
	"regexp"

	"github.com/tdewolff/minify/v2"
	"github.com/tdewolff/minify/v2/css"
	"github.com/tdewolff/minify/v2/html"
	"github.com/tdewolff/minify/v2/js"
)

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: webui html|css|js")
		os.Exit(2)
	}
	m := minify.New()
	m.AddFunc("text/css", css.Minify)
	m.AddFuncRegexp(regexp.MustCompile(`^(application|text)/(x-)?(java|ecma)script$`), js.Minify)
	// The pages rely on input[type=text] selectors, so default attributes stay.
	m.Add("text/html", &html.Minifier{KeepDefaultAttrVals: true, KeepDocumentTags: true, KeepEndTags: true})

	types := map[string]string{"html": "text/html", "css": "text/css", "js": "application/javascript"}
	t, ok := types[os.Args[1]]
	if !ok {
		fmt.Fprintln(os.Stderr, "unknown type:", os.Args[1])
		os.Exit(2)
	}
	if err := m.Minify(t, os.Stdout, os.Stdin); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
