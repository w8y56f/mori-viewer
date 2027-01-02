variant=${1:-dev}
name="Mori Viewer"
identifier=com.stone.mori-viewer
case "$variant" in
  dev) name="$name Dev"; identifier="$identifier.dev" ;;
  release) ;;
  *) echo "Expected dev or release" >&2; exit 2 ;;
esac
app="build/$name.app"
