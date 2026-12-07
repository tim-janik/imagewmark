#!/usr/bin/env bash
# Licensed under the GNU GPL-3.0+: https://www.gnu.org/licenses/gpl-3.0.html
set -Eeuo pipefail

test "_${1-}" = _-x && { shift ; set -x ; }

# Fetch a CI test image collection into tests/images/.
# Photos: Kodak, BSDS500, Urban100, DIV2K, exif-samples (CC BY-SA 4.0),
# metadata-extractor-images (free to use).
# Sources are only ever downscaled.

SRCDIR="$(dirname "$0")"
IMAGEDIR="$SRCDIR/images"
CACHEDIR="$SRCDIR/images-cache"

# Pinned sources, fetched from GitHub for CI
KODAK_COMMIT='dd2e1105fe8d9afe1120cd7e4c0e5e41f509a81b'
BSDS_COMMIT='a04b7c6c3a9f0ace74bf205c72a43d32e1c72722'
URBAN_COMMIT='0867a0e1f2b0b6d35b567f3c75dfb370f50db26b'
DIV2K_COMMIT='d5dae61ed77c78eb8589fa22696a995e03d7b63d'
EXIF_COMMIT='5332a9cf0220e9c6c93f88a187daa90808051e10'
ME_COMMIT='7b56b649039c57903bcd5cbe9846ab81eb518ec4'

KODAK_BASE="https://raw.githubusercontent.com/MohamedBakrAli/Kodak-Lossless-True-Color-Image-Suite/$KODAK_COMMIT"
BSDS_BASE="https://raw.githubusercontent.com/BIDS/BSDS500/$BSDS_COMMIT"
URBAN_BASE="https://raw.githubusercontent.com/502408764/Urban100/$URBAN_COMMIT"
DIV2K_BASE="https://raw.githubusercontent.com/Benjamin-Wegener/DIV2K/$DIV2K_COMMIT"
EXIF_BASE="https://raw.githubusercontent.com/ianare/exif-samples/$EXIF_COMMIT"
ME_BASE="https://raw.githubusercontent.com/drewnoakes/metadata-extractor-images/$ME_COMMIT"

BSDS_TRAIN=(
  100075 105053 112082 118035 126039 138032 145053 153077 159045 164074
  176019 181079 187039 189003 20008 216053 227040 232038 24004 247085
  254054 271031 286092 309004 317080 35058 365073 374067 41025 46076
  59078 65019 68077 8143 97017
)
BSDS_TEST=(
  100007 102062 105027 108004 112090 120093 134067 141048 15011 159022
  163004 175083 187058 189096 20069 207038 220003 226043 23050 247003
  253092 268074 288024 302022 317043 335094 36046 384089 41006 45000
  6046 69007 77062 81066 97010
)

die() { echo "$0: $*" >&2; exit 1; }

usage()
{
  cat <<EOF
Usage: $0 [--fetch] [--clean] [--purge]

Fetch the CI image collection into:
  $IMAGEDIR

Options:
  --fetch     Fetch photo images from GitHub (default)
  --clean     Remove existing images
  --purge     Remove the download cache
  --help      Show this help

With no options, images are fetched. --clean and --purge used alone only
remove their files; combine them with --fetch to download again.
EOF
}

CLEAN=
PURGE=
FETCH=
for arg in "$@"; do
  case "$arg" in
    --fetch)	FETCH=1 ;;
    --clean)	CLEAN=1 ;;
    --purge)	PURGE=1 ;;
    --help|-h)	usage; exit 0 ;;
    *)		usage >&2; die "unknown option: $arg" ;;
  esac
done
test -n "$FETCH$CLEAN$PURGE" || FETCH=1

mkdir -p "$IMAGEDIR"
if test -n "$CLEAN"; then
  rm -rf "$IMAGEDIR"
  echo "Cleaned: $IMAGEDIR"
fi
if test -n "$PURGE"; then
  rm -rf "$CACHEDIR"
  echo "Purged:  $CACHEDIR"
fi

command -v convert >/dev/null || die "missing tool: convert"
if test -n "$FETCH"; then
  command -v curl >/dev/null || die "missing tool: curl"
  mkdir -p "$CACHEDIR"
fi

fetch()
{
  local url=$1 file=$2
  if test -s "$file"; then
    return
  fi
  echo "  FETCH   ${file##*/}"
  curl -fL --retry 3 --retry-delay 2 --connect-timeout 30 -o "$file.tmp" "$url"
  mv "$file.tmp" "$file"
}

prepare()
{
  local url=$1 target=$2 name=$3
  local src="$CACHEDIR/$name"
  fetch "$url" "$src"
  # never upscale: cap the long edge at the native source resolution
  local native size
  native=$(identify -format '%[fx:max(w,h)]' "${src}[0]")
  size=$target
  (( size > native )) && size=$native
  local stem=${name%.*} ext=${name##*.}
  local dst="$IMAGEDIR/$stem-$size.$ext"
  if test -s "$dst"; then
    return
  fi
  local tmp="$IMAGEDIR/$stem-$size.tmp.$ext"
  if (( size < native )); then
    echo "  RESIZE  ${dst##*/}"
    convert "$src" -resize "${size}x${size}" -quality 92 "$tmp"
  else
    echo "  KEEP    ${dst##*/}"
    cp "$src" "$tmp"
  fi
  mv "$tmp" "$dst"
}

add_exif()
{
  prepare "$EXIF_BASE/$1" "$2" "exif-samples-$3"
}

add_mdata()
{
  prepare "$ME_BASE/$1" "$2" "metadata-extractor-$3"
}

if test -n "$FETCH"; then
  # 24 Kodak images, 768x512 natively.
  for i in {01..24}; do
    prepare "$KODAK_BASE/PhotoCD_PCD0992/$i.png" 768 "kodak-$i.jpg"
  done

  # 70 BSDS500 images, 481x321 natively, so they stay at their native size.
  for name in "${BSDS_TRAIN[@]}"; do
    prepare "$BSDS_BASE/BSDS500/data/images/train/$name.jpg" 512 "bsds500-train-$name.jpg"
  done
  for name in "${BSDS_TEST[@]}"; do
    prepare "$BSDS_BASE/BSDS500/data/images/test/$name.jpg" 512 "bsds500-test-$name.jpg"
  done

  # 25 Urban100 images, 1024 on the long edge, split between 1024 and 960.
  for i in {1..25}; do
    name=$(printf 'img%03d.png' "$i")
    if (( i <= 15 )); then target=1024; else target=960; fi
    prepare "$URBAN_BASE/HR/$name" "$target" "urban100-$(printf '%03d' "$i").jpg"
  done

  # 15 DIV2K validation images: 3 at 2k, 12 at 1920.
  for i in {1..15}; do
    num=$((800 + i))
    name=$(printf '%04d.jpeg' "$num")
    if (( i <= 3 )); then target=2048; else target=1920; fi
    prepare "$DIV2K_BASE/DIV2K_valid_HR/$name" "$target" "div2k-$(printf '%04d' "$num").jpg"
  done

  add_exif "jpg/Reconyx_HC500_Hyperfire.jpg" 1024 "Reconyx_HC500_Hyperfire.jpg"
  add_exif "jpg/mobile/HMD_Nokia_8.3_5G_hdr.jpg" 1200 "HMD_Nokia_8.3_5G_hdr.jpg"
  add_exif "jpg/hdr/iphone_hdr_YES.jpg" 1200 "iphone_hdr_YES.jpg"
  add_exif "jpg/hdr/canon_hdr_YES.jpg" 1024 "canon_hdr_YES.jpg"
  add_exif "jpg/gps/DSCN0010.jpg" 640 "DSCN0010.jpg"
  add_exif "jpg/orientation/landscape_1.jpg" 640 "landscape_1.jpg"
  # 100x68 and 100x72 originals are thumbnails, use full-size photos instead
  add_exif "jpg/tests/11-tests.jpg" 768 "11-tests.jpg"
  add_exif "jpg/exif-org/nikon-e950.jpg" 768 "nikon-e950.jpg"

  add_mdata "jpg/Canon%20EOS%20100D.jpg" 1200 "Canon_EOS_100D.jpg"
  add_mdata "jpg/Apple%20iPhone%204S.jpg" 1200 "Apple_iPhone_4S.jpg"
  add_mdata "webp/Nikon%20Coolpix%20P7000.webp" 1200 "Nikon_Coolpix_P7000.webp"
  add_mdata "webp/Photo%20%281%29.webp" 960 "Photo_1.webp"
  add_mdata "png/Issue%20356%20%28dotnet%29.png" 1024 "Issue_356.png"
  add_mdata "png/Issue%20280%20%28dotnet%29.png" 640 "Issue_280.png"
  add_mdata "tif/Issue%20151.tif" 960 "Issue_151.tif"
  add_mdata "tif/Epson%20PerfectionV800.tiff" 1200 "Epson_PerfectionV800.tiff"
fi

echo
echo "Test images:  $IMAGEDIR"
echo "Images:       $(find "$IMAGEDIR" -maxdepth 1 -type f | wc -l)"
