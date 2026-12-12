#!/usr/bin/env bash
# Licensed under the GNU GPL-3.0+: https://www.gnu.org/licenses/gpl-3.0.html
set -Eeuo pipefail

test "_${1-}" = _-x && { shift ; set -x ; }

# Fetch a CI test image collection into tests/images/.
# Photos: Kodak, Urban100, DIV2K, exif-samples (CC BY-SA 4.0),
# metadata-extractor-images (free to use).
# Sources are only ever downscaled.
# Patterns: flat areas, checkerboard, stripes, grids, shapes, gradients,
# plasma, noise and our simple SVG, generated with ImageMagick.
# Tricky formats: a 16-bit RGBA TIFF cutout with Adobe RGB ICC profile and a
# CMYK JPEG.
# wide and high, and at most one image is larger than 1200px.

SRCDIR="$(dirname "$0")"
IMAGEDIR="$SRCDIR/images"
CACHEDIR="$SRCDIR/images-cache"

# Pinned sources, fetched from GitHub for CI
KODAK_COMMIT='dd2e1105fe8d9afe1120cd7e4c0e5e41f509a81b'
URBAN_COMMIT='0867a0e1f2b0b6d35b567f3c75dfb370f50db26b'
DIV2K_COMMIT='d5dae61ed77c78eb8589fa22696a995e03d7b63d'
EXIF_COMMIT='5332a9cf0220e9c6c93f88a187daa90808051e10'
ME_COMMIT='7b56b649039c57903bcd5cbe9846ab81eb518ec4'

KODAK_BASE="https://raw.githubusercontent.com/MohamedBakrAli/Kodak-Lossless-True-Color-Image-Suite/$KODAK_COMMIT"
URBAN_BASE="https://raw.githubusercontent.com/502408764/Urban100/$URBAN_COMMIT"
DIV2K_BASE="https://raw.githubusercontent.com/Benjamin-Wegener/DIV2K/$DIV2K_COMMIT"
EXIF_BASE="https://raw.githubusercontent.com/ianare/exif-samples/$EXIF_COMMIT"
ME_BASE="https://raw.githubusercontent.com/drewnoakes/metadata-extractor-images/$ME_COMMIT"

die() { echo "$0: $*" >&2; exit 1; }

usage()
{
  cat <<EOF
Usage: $0 [--all | --fetch | --generate] [--clean] [--purge]

Fetch and/or generate the CI image collection in:
  $IMAGEDIR

Options:
  --all       Fetch photos and generate patterns (default)
  --fetch     Fetch photo images from GitHub
  --generate  Generate synthetic pattern images
  --clean     Remove existing images
  --purge     Remove the download cache
  --help      Show this help

Without a set option, --clean and --purge only remove their files.
Use --clean with --fetch or --generate to validate one set in isolation.
EOF
}

CLEAN=
PURGE=
FETCH=
GENERATE=
SELECTED=
for arg in "$@"; do
  case "$arg" in
    --all)	FETCH=1; GENERATE=1; SELECTED=1 ;;
    --fetch)	FETCH=1; SELECTED=1 ;;
    --generate)	GENERATE=1; SELECTED=1 ;;
    --clean)	CLEAN=1 ;;
    --purge)	PURGE=1 ;;
    --help|-h)	usage; exit 0 ;;
    *)		usage >&2; die "unknown option: $arg" ;;
  esac
done
if test -z "$SELECTED" && test -z "$CLEAN$PURGE"; then
  FETCH=1
  GENERATE=1
  SELECTED=1
fi

mkdir -p "$IMAGEDIR"
if test -n "$CLEAN"; then
  rm -rf "$IMAGEDIR"
  echo "Cleaned: $IMAGEDIR"
fi
if test -n "$PURGE"; then
  rm -rf "$CACHEDIR"
  echo "Purged:  $CACHEDIR"
fi
if test -z "$SELECTED"; then
  exit 0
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
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 30 -o "$file.tmp" "$url"
  mv "$file.tmp" "$file"
}

prepare()
{
  local url=$1 target=$2 name=$3
  shift 3 # extra arguments go to convert, only used for resized sources
  local stem=${name%.*} ext=${name##*.}
  local src="$CACHEDIR/$stem.${url##*.}"
  fetch "$url" "$src"
  # never upscale: cap the long edge at the native source resolution
  local native size
  native=$(identify -format '%[fx:max(w,h)]' "${src}[0]")
  size=$target
  (( size > native )) && size=$native
  # unchanged copies keep the source format, so use its extension
  (( size < native )) || ext=${src##*.}
  local dst="$IMAGEDIR/$stem-$size.$ext"
  if test -s "$dst"; then
    return
  fi
  local tmp="$IMAGEDIR/$stem-$size.tmp.$ext"
  if (( size < native )); then
    echo "  RESIZE  ${dst##*/}"
    convert "$src" -resize "${size}x${size}" -quality 92 "$@" "$tmp"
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
  prepare "$ME_BASE/$1" "$2" "metadata-extractor-$3" "${@:4}"
}

make_image()
{
  local out=$1 geometry=$2
  shift 2
  local dst="$IMAGEDIR/$out"
  if test -s "$dst"; then
    return
  fi
  echo "  GENERATE $out"
  local tmp="$dst.tmp.${dst##*.}"
  convert -size "$geometry" "$@" "$tmp"
  mv "$tmp" "$dst"
}

make_checker()
{
  local out=$1 geometry=$2 cell=$3
  local w=${geometry%x*} h=${geometry#*x}
  local draws="" x y
  for (( y=0; y<h; y+=cell )); do
    for (( x=0; x<w; x+=cell )); do
      if (( ((x / cell) + (y / cell)) % 2 )); then
        draws+="rectangle $x,$y $((x + cell - 1)),$((y + cell - 1)) "
      fi
    done
  done
  make_image "$out" "$geometry" xc:white -fill black -draw "$draws"
}

make_stripes()
{
  local out=$1 geometry=$2 width=$3 dir=$4
  local w=${geometry%x*} h=${geometry#*x}
  local draws="" i
  if test "$dir" = v; then
    for (( i=0; i<w; i+=2 * width )); do
      draws+="rectangle $i,0 $((i + width - 1)),$((h - 1)) "
    done
  else
    for (( i=0; i<h; i+=2 * width )); do
      draws+="rectangle 0,$i $((w - 1)),$((i + width - 1)) "
    done
  fi
  make_image "$out" "$geometry" xc:white -fill black -draw "$draws"
}

make_grid()
{
  local out=$1 geometry=$2 step=$3 width=$4
  local w=${geometry%x*} h=${geometry#*x}
  local draws="" i
  for (( i=0; i<w; i+=step )); do
    draws+="rectangle $i,0 $((i + width - 1)),$((h - 1)) "
  done
  for (( i=0; i<h; i+=step )); do
    draws+="rectangle 0,$i $((w - 1)),$((i + width - 1)) "
  done
  make_image "$out" "$geometry" xc:white -fill black -draw "$draws"
}

make_shapes()
{
  local out=$1 size=$2
  local half=$((size / 2)) quarter=$((size / 4)) three=$((size * 3 / 4)) stroke=$((size / 128))
  make_image "$out" "${size}x${size}" xc:white \
	     -fill '#3264cc' -draw "circle $half,$half $half,$quarter" \
	     -fill '#cc3232' -draw "rectangle $quarter,$three $three,$((size * 7 / 8))" \
	     -fill none -stroke '#111111' -strokewidth "$stroke" \
	     -draw "line 0,0 $((size - 1)),$((size - 1)) polygon $half,0 $((size - 1)),$((size - 1)) $((size - 1)),0"
}

make_svg()
{
  local out=$1
  local dst="$IMAGEDIR/$out"
  if test -s "$dst"; then
    return
  fi
  echo "  GENERATE $out"
  local tmp="$dst.tmp.${dst##*.}"
  # example01.svg is 400x400: render it at 2x density instead of upscaling a raster
  convert -density 192 "$SRCDIR/example01.svg" \
	  -background white -alpha remove -alpha off "$tmp"
  mv "$tmp" "$dst"
}

if test -n "$FETCH"; then
  # 5 Kodak images, 768x512 natively, including two portrait photos.
  for i in 01 04 11 17 24; do
    prepare "$KODAK_BASE/PhotoCD_PCD0992/$i.png" 768 "kodak-$i.png"
  done

  # 5 Urban100 images, 1024 or 960 on the long edge.
  for i in 1 6 11 19 21; do
    name=$(printf 'img%03d.png' "$i")
    if (( i <= 15 )); then target=1024; else target=960; fi
    prepare "$URBAN_BASE/HR/$name" "$target" "urban100-$(printf '%03d' "$i").jpg"
  done

  # One DIV2K validation image at 1920px, the only image above 1200px.
  prepare "$DIV2K_BASE/DIV2K_valid_HR/0804.jpeg" 1920 "div2k-0804.jpg"

  add_exif "jpg/Reconyx_HC500_Hyperfire.jpg" 1024 "Reconyx_HC500_Hyperfire.jpg"
  add_exif "jpg/mobile/HMD_Nokia_8.3_5G_hdr.jpg" 1200 "HMD_Nokia_8.3_5G_hdr.jpg"
  add_exif "jpg/hdr/iphone_hdr_YES.jpg" 1200 "iphone_hdr_YES.jpg"
  # 100x68 and 100x72 originals are thumbnails, use full-size photos instead
  add_exif "jpg/tests/11-tests.jpg" 768 "11-tests.jpg"

  add_mdata "jpg/Canon%20EOS%20100D.jpg" 1200 "Canon_EOS_100D.jpg"
  add_mdata "webp/Nikon%20Coolpix%20P7000.webp" 1200 "Nikon_Coolpix_P7000.webp"
  add_mdata "tif/Issue%20151.tif" 960 "Issue_151.tif"
  add_mdata "png/Issue%20356%20%28dotnet%29.png" 1024 "Issue_356.png"

  # Tricky formats: a cutout with transparent background and Adobe RGB profile
  # as 16-bit RGBA TIFF, and a CMYK JPEG.
  add_mdata "png/Issue%20195%20%28dotnet%29.png" 1200 "Issue_195-rgba16-adobergb.tif" -depth 16 -compress zip
  prepare "$DIV2K_BASE/DIV2K_valid_HR/0823.jpeg" 1024 "div2k-0823-cmyk.jpg" -colorspace CMYK
fi

if test -n "$GENERATE"; then
  # Generated patterns: flat areas, checkerboards, stripes, grids, shapes,
  # gradients, plasma, noise and the example SVG.
  make_image synthetic-flat-black-512.png 512x512 xc:black
  make_image synthetic-flat-gray-768.png 768x768 xc:gray50
  make_image synthetic-half-1024.png 1024x1024 xc:white -fill black -draw 'rectangle 0,0 511,1023'
  make_image synthetic-quarters-1200.png 1200x1200 xc:white \
	     -fill '#cc3232' -draw 'rectangle 0,0 599,599' \
	     -fill '#3232cc' -draw 'rectangle 600,0 1199,599' \
	     -fill '#32cc32' -draw 'rectangle 0,600 599,1199' \
	     -fill '#cccc32' -draw 'rectangle 600,600 1199,1199'

  make_checker synthetic-checker-960-16.png 960x960 16

  make_stripes synthetic-stripes-h-640-16.png 640x640 16 h
  make_stripes synthetic-stripes-v-1200-64.png 1200x1200 64 v

  make_grid synthetic-grid-768-64.png 768x768 64 8
  make_shapes synthetic-shapes-540.png 540
  make_svg synthetic-svg-800.png

  make_image synthetic-gradient-1024.png 1024x1024 gradient:black-white
  make_image synthetic-plasma-1024.png 1024x1024 -seed 1 plasma:fractal
  make_image synthetic-noise-1024.png 1024x1024 -seed 1 xc:gray +noise Random
fi

echo
echo "Test images:  $IMAGEDIR"
echo "Images:       $(find "$IMAGEDIR" -maxdepth 1 -type f | wc -l)"
