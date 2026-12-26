"""Stands in for curl: 'downloads' from the folder named by its first argument."""
import shutil, sys
shutil.copy(sys.argv[1] + '/' + sys.argv[-1].rsplit('/', 1)[1], sys.argv[sys.argv.index('-o') + 1])
