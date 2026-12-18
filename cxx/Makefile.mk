# Licensed under the GNU GPL-3.0+: https://www.gnu.org/licenses/gpl-3.0.html

# Prefer clang++ if available
ifeq ($(origin CXX),default)
  CXX := $(shell command -v clang++ >/dev/null 2>&1 && echo clang++ || echo '$(CXX)')
endif
CXXSTD		:= -std=gnu++17
CXXFLAGS	:= -Wall -O3 -g
LDLIBS		:= -lOpenImageIO -lOpenImageIO_Util -lgcrypt
CXXDEPS		:=
LINK		 = $(CXX) $(CXXSTD) $(LDFLAGS)
CCACHE		?= $(shell command -v ccache >/dev/null 2>&1 && echo ccache)

# Dependency tracking
include $(wildcard ./*.d ./*/*.d)

# == OpenCV 4 or 5 ==
# Prefer opencv4.pc, fall back to opencv5.pc; configure one with: make OPENCV_PC=opencv5
cxx/opencv.pc	!= for pc in $(or $(OPENCV_PC), opencv5 opencv4) ; do pkg-config --exists $$pc && { echo $$pc && break ; } ; done
ifeq ($(cxx/opencv.pc),)
$(error Failed to find OpenCV via pkg-config)
endif
cxx/opencv.cflags != pkg-config --cflags $(cxx/opencv.pc)
cxx/opencv.libs	  != pkg-config --libs $(cxx/opencv.pc)

# == libvips ==
cxx/libvips.cflags != pkg-config --cflags vips-cpp
cxx/libvips.libs   != pkg-config --libs vips-cpp
ifeq ($(cxx/libvips.cflags)$(cxx/libvips.libs),)
$(error Failed to find libvips C++ bindings (vips-cpp.pc) via pkg-config)
endif

# == libcli11-dev ==
CLI11_VERSION	:= v2.6.2
CLI11_URL	:= 'https://github.com/CLIUtils/CLI11/releases/download/$(CLI11_VERSION)/CLI11.hpp'
CLI11_SHA256	:= 227a16fe5f9f8ada80c3c409492475536f597e7bd83a6c26eacc3c8c149a9295
cxx/3rdparty/CLI11/CLI11.hpp:
	$Q mkdir -p cxx/3rdparty/CLI11/
	$Q wget -O $@.tmp $(CLI11_URL)
	$Q echo "$(CLI11_SHA256)  $@.tmp" | sha256sum -c -
	$Q mv $@.tmp $@
CXXDEPS += cxx/3rdparty/CLI11/CLI11.hpp

# == C++ Rules ==
# == Implicit Rules ==
compiledefs     = $(DEFS) $(EXTRA_DEFS) $($<.DEFS) $($@.DEFS) $(INCLUDES) $(EXTRA_INCLUDES) $($<.INCLUDES) $($@.INCLUDES)
compilecxxflags = $(CXXFLAGS) $(EXTRA_FLAGS) $($<.FLAGS) $($@.FLAGS) -MQ $@ -MMD -MF $@.d
%.o: %.cc
	$(QECHO) CXX $@
	$Q $(CCACHE) $(CXX) $(CXXSTD) $(compiledefs) $(compilecxxflags) -o $@ -c $<
CLEANFILES += cxx/*.o cxx/*.o.d cxx/*.map

cxx/version_deps != test -e .git && git rev-parse --git-path HEAD --git-path logs/HEAD --git-path refs/tags --git-path packed-refs  || true
cxx/version.o: .version cxx/version.hh cxx/Makefile.mk $(wildcard $(cxx/version_deps))
	$(QECHO) CXX $@
	$Q printf '#include "version.hh"\nconst char imagewmark_version[] = "%s";\n' '$(patsubst v%,%,$(version_info))' \
	  | $(CXX) $(CXXSTD) $(compiledefs) $(CXXFLAGS) $(EXTRA_FLAGS) -I cxx -x c++ -c -o $@ -

# == cxx/imagewmark (add only) ==
cxx/imagewmark.sources := cxx/imagewmark-add.cc cxx/utils.cc cxx/random.cc cxx/convcode.cc cxx/embed.cc cxx/jpeg_quality.cc
cxx/imagewmark.objects := $(cxx/imagewmark.sources:.cc=.o)
cxx/imagewmark.LIBS    := $(cxx/libvips.libs)
$(cxx/imagewmark.objects): $(CXXDEPS)
cxx/embed.cc.FLAGS     := $(cxx/libvips.cflags)
cxx/imagewmark: $(cxx/imagewmark.objects) cxx/version.o
	$(QGEN)
	$Q $(LINK) cxx/version.o $(cxx/imagewmark.objects) $(LDLIBS) $($@.LIBS) -o $@ -Wl,--print-map >$@.map
ALL_TARGETS += cxx/imagewmark

# == cxx/wmops (get and helpers) ==
cxx/wmops.sources := cxx/wmops.cc cxx/utils.cc cxx/random.cc cxx/convcode.cc cxx/jpeg_quality.cc
cxx/wmops.objects := $(cxx/wmops.sources:.cc=.o)
cxx/wmops.LIBS    := $(cxx/opencv.libs)
$(cxx/wmops.objects): $(CXXDEPS)
cxx/wmops: $(cxx/wmops.objects) cxx/version.o
	$(QGEN)
	$Q $(LINK) cxx/version.o $(cxx/wmops.objects) $(LDLIBS) $($@.LIBS) -o $@ -Wl,--print-map >$@.map
ALL_TARGETS += cxx/wmops

# == cxx/peaks2grid ==
cxx/peaks2grid.sources := cxx/peaks2grid.cc
cxx/peaks2grid.objects := $(cxx/peaks2grid.sources:.cc=.o)
cxx/peaks2grid.cc.FLAGS := $(cxx/opencv.cflags)
cxx/peaks2grid.LIBS     := $(cxx/opencv.libs)
cxx/peaks2grid: $(cxx/peaks2grid.objects) cxx/version.o
	$(QGEN)
	$Q $(LINK) cxx/version.o $(cxx/peaks2grid.objects) $(LDLIBS) $($@.LIBS) -o $@ -Wl,--print-map >$@.map
ALL_TARGETS += cxx/peaks2grid

# == cxx/cornersync ==
cxx/cornersync.sources := cxx/cornersync.cc
cxx/cornersync.objects := $(cxx/cornersync.sources:.cc=.o)
cxx/cornersync.cc.FLAGS := $(cxx/opencv.cflags)
cxx/cornersync.LIBS     := $(cxx/opencv.libs)
cxx/cornersync: $(cxx/cornersync.objects) cxx/version.o
	$(QGEN)
	$Q $(LINK) cxx/version.o $(cxx/cornersync.objects) $(LDLIBS) $($@.LIBS) -o $@ -Wl,--print-map >$@.map
ALL_TARGETS += cxx/cornersync

# == Tests ==
cxx/test-convcode-check: cxx/wmops
	$(QCHECK)
	$Q cxx/wmops convcode-check
	$(QOK)
cxx/test-jpeg-quality: cxx/wmops tests/jpeg-quality.sh
	$(QCHECK)
	$Q bash tests/jpeg-quality.sh cxx/wmops
	$(QOK)
cxx/check: cxx/test-convcode-check cxx/test-jpeg-quality
.PHONY: cxx/check cxx/test-convcode-check cxx/test-jpeg-quality cxx/test-imagewmark-add
check: cxx/check

# == test add --py ==
cxx/check-add--py-768: .version imagewmark cxx/peaks2grid cxx/cornersync
	$Q echo '  CHECK   ' $@
	$Q $(IMCONVERT) tests/example01.svg -resize 768 $@.png
	$Q ./cxx/imagewmark add --py $@.png $@.wm.png $(src/watermark)
	$Q ./imagewmark get $@.wm.png --json $@.json
	$Q grep -qE '\b$(src/watermark)\b' $@.json || \
		{ echo "$@.png: failed to detect watermark" >&2 ; false ; }
	$Q rm $@.png $@.wm.png $@.json
	$Q echo '  OK      ' $@
.PHONY: cxx/check-add--py-768

# == test add --cxx ==
cxx/check-add--cxx-768: .version imagewmark cxx/peaks2grid cxx/cornersync
	$Q echo '  CHECK   ' $@
	$Q $(IMCONVERT) tests/example01.svg -resize 768 $@.png
	$Q ./cxx/imagewmark add $@.png $@.wm.png $(src/watermark)
	$Q ./imagewmark get $@.wm.png --json $@.json
	$Q grep -qE '\b$(src/watermark)\b' $@.json || \
		{ echo "$@.png: failed to detect watermark" >&2 ; false ; }
	$Q set -Ee ; tmpdir=$$(mktemp -d) ; \
		trap 'rm -rf "$$tmpdir"' EXIT ; \
		printf 'sentinel\n' > "$$tmpdir/out.png" ; \
		./cxx/imagewmark add $@.png "$$tmpdir/out.png" 000000000000000000000000000000012 2>"$$tmpdir/oversize" && exit 1 ; \
		grep -q 'at most 32 hex digits' "$$tmpdir/oversize" ; \
		! ./cxx/imagewmark add "$$tmpdir/missing" "$$tmpdir/out.png" $(src/watermark) 2>"$$tmpdir/default" ; \
		! ./cxx/imagewmark add -vv "$$tmpdir/missing" "$$tmpdir/out.png" $(src/watermark) >"$$tmpdir/debug" 2>&1 ; \
		grep -q 'error processing' "$$tmpdir/default" && grep -q 'error processing' "$$tmpdir/debug" || exit 1 ; \
		grep -qx sentinel "$$tmpdir/out.png" ; \
		printf 'invalid image\n' > "$$tmpdir/invalid" ; \
		! ./cxx/imagewmark add "$$tmpdir/invalid" "$$tmpdir/out.png" $(src/watermark) >/dev/null 2>&1 ; \
		grep -qx sentinel "$$tmpdir/out.png" ; \
		chmod 640 $@.png ; \
		./cxx/imagewmark add -v $@.png "$$tmpdir/out.png" $(src/watermark) 2>"$$tmpdir/verbose" ; \
		grep -q ': written:' "$$tmpdir/verbose" ; \
		test "$$(stat -c %a "$$tmpdir/out.png")" = 640 ; \
		long_name=$$(printf '%0250d' 0).png ; \
		./cxx/imagewmark add $@.png "$$tmpdir/$$long_name" $(src/watermark) ; \
		test -f "$$tmpdir/$$long_name" ; \
		mkdir "$$tmpdir/dir.png" ; \
		! ./cxx/imagewmark add $@.png "$$tmpdir/dir.png" $(src/watermark) >/dev/null 2>&1 ; \
		test -d "$$tmpdir/dir.png" ; \
		test -z "$$(find "$$tmpdir" -name '*.imagewmark-*' -print -quit)"
	$Q rm $@.png $@.wm.png $@.json
	$Q echo '  OK      ' $@
.PHONY: cxx/check-add--cxx-768
cxx/check: cxx/check-add--py-768 cxx/check-add--cxx-768
