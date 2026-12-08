# Licensed under the GNU GPL-3.0+: https://www.gnu.org/licenses/gpl-3.0.html
all:	# default target

SHELL		:= /bin/bash -o pipefail
version_info	!= bash version.sh
version		:= $(word 1, $(version_info))
version_date	:= $(wordlist 2, 4, $(version_info))
version_bits	 = $(subst _, , $(subst -, , $(subst ., , $(version))))
PKGVERSION	 = $(word 1, $(version_bits)).$(word 2, $(version_bits))
ifeq ($(and $(word 3, $(version_bits)),$(word 4, $(version_info))),)
$(error Missing version information, need git describe or version.sh)
endif
ALL_TARGETS	:=
Q		:= $(if $(findstring 1, $(V)),, @)
QGEN		 = @echo '  GEN     ' $@
QSKIP		:= $(if $(findstring s,$(MAKEFLAGS)),: )
QECHO		 = @QECHO() { Q1="$$1"; shift; QR="$$*"; QOUT=$$(printf '  %-8s ' "$$Q1" ; echo "$$QR") && $(QSKIP) echo "$$QOUT"; }; QECHO
QCHECK		 = $(QECHO) CHECK $@
QOK		 = $(QECHO) OK $@
PANDOC		:= pandoc
CLEANDIRS	:=
CLEANFILES	 = $(ALL_TARGETS)

# == Paths ==
# Installation locations
PREFIX	?= /usr/local
BINDIR	?= $(PREFIX)/bin
LIBEXEC	?= libexec/imagewmark-$(PKGVERSION)
PRJDIR	?= $(PREFIX)/$(LIBEXEC)

# == Versioning ==
version:
	@echo "$(version)  $(version_date)"
.PHONY: version

# == Subdir Makefiles ==
include src/Makefile.mk
include cxx/Makefile.mk
include doc/Makefile.mk

# Rules
imagewmark: cxx/imagewmark
	$(QGEN)
	$Q ln -sf cxx/imagewmark $@
ALL_TARGETS += imagewmark

# == install ==
install:
	$(QGEN)
	mkdir -p $(DESTDIR)$(BINDIR) $(DESTDIR)$(PRJDIR) $(DESTDIR)$(PRJDIR)/src $(DESTDIR)$(PRJDIR)/cxx $(DESTDIR)$(PRJDIR)/doc $(DESTDIR)$(PREFIX)/share/man/man1
	cp -Pp imagewmark $(DESTDIR)$(PRJDIR)
	bash version.sh -bake > $(DESTDIR)$(PRJDIR)/version.sh
	cp -Pp src/*.py $(DESTDIR)$(PRJDIR)/src
	cp -Pp cxx/cornersync cxx/peaks2grid cxx/imagewmark cxx/wmops $(DESTDIR)$(PRJDIR)/cxx
	cp -Pp doc/imagewmark.1 doc/imagewmark-arch.html $(DESTDIR)$(PRJDIR)/doc
	ln -sf ../../../$(LIBEXEC)/doc/imagewmark.1 $(DESTDIR)$(PREFIX)/share/man/man1/imagewmark-$(PKGVERSION).1
	ln -sf imagewmark-$(PKGVERSION).1 $(DESTDIR)$(PREFIX)/share/man/man1/imagewmark.1
	ln -sf ../$(LIBEXEC)/imagewmark $(DESTDIR)$(BINDIR)/imagewmark-$(PKGVERSION)
	ln -sf imagewmark-$(PKGVERSION) $(DESTDIR)$(BINDIR)/imagewmark
uninstall:
	$(QGEN)
	test "$$(readlink $(DESTDIR)$(BINDIR)/imagewmark)" != "imagewmark-$(PKGVERSION)" \
	|| rm -f $(DESTDIR)$(BINDIR)/imagewmark $(DESTDIR)$(PREFIX)/share/man/man1/imagewmark.1
	test "$$(readlink -f $(DESTDIR)$(BINDIR)/imagewmark-$(PKGVERSION))" != "$$(readlink -f $(DESTDIR)$(PRJDIR)/imagewmark)" \
	|| rm -f $(DESTDIR)$(BINDIR)/imagewmark-$(PKGVERSION) $(DESTDIR)$(PREFIX)/share/man/man1/imagewmark-$(PKGVERSION).1
	rm -rf $(DESTDIR)$(PRJDIR)

# == installcheck ==
# verify that the installed imagewmark can process WMs
INSTALLED_IMAGEWMARK := $(DESTDIR)$(PRJDIR)/imagewmark
installcheck:
	@$(eval TDIR != mktemp --tmpdir -d iwm.XXXXXX)
	$(QGEN)
	$Q convert tests/example01.svg $(TDIR)/iwmtest01.png
	$Q cd $(TDIR) && $(INSTALLED_IMAGEWMARK) add iwmtest01.png iwmtest01wm.png 1234abcd00
	$Q cd $(TDIR) && $(INSTALLED_IMAGEWMARK) get --cornersync=on  iwmtest01wm.png >wm-cs.out && fgrep -q 1234abcd00 wm-cs.out
	$Q cd $(TDIR) && $(INSTALLED_IMAGEWMARK) get --cornersync=off iwmtest01wm.png >wm-nc.out && fgrep -q 1234abcd00 wm-nc.out
	$Q rm -r $(TDIR)

# == dist ==
# DIST_VERSION overrides the release version, e.g. a nightly tag plus -g<hash>; dist bakes it into version.sh.
dist:
	$(eval version := $(patsubst v%,%,$(or $(DIST_VERSION),$(version))))
	$(eval distname := imagewmark-$(version))
	$(QECHO) MAKE $(distname).tar.zst
	$Q git describe --dirty | grep -qve -dirty || echo -e "#\n# $@: WARNING: working tree is dirty\n#"
	$Q rm -r -f artifacts/ && mkdir -p artifacts/ && bash version.sh -bake '$(DIST_VERSION)' > artifacts/version.sh && chmod +x artifacts/version.sh
	$Q # Generate ChangeLog with ^^-prefixed records. Tab-indent commit bodies, kill whitespaces and multi-newlines
	$Q git log --abbrev=13 --date=short --first-parent HEAD	\
		--pretty='^^%ad  %an 	# %h%n%n%B%n'		>  artifacts/ChangeLog \
	&& sed 's/^/	/; s/^	^^// ; s/[[:space:]]\+$$// '	-i artifacts/ChangeLog \
	&& sed '/^\s*$$/{ N; /^\s*\n\s*$$/D }'			-i artifacts/ChangeLog
	$Q # Generate and compress artifacts/*.tar.zst
	$Q git archive --prefix=$(distname)/ --add-file artifacts/ChangeLog --add-file artifacts/version.sh -o artifacts/$(distname).tar HEAD ':!version.sh'
	$Q rm artifacts/version.sh
	$Q zstd --ultra -22 --rm artifacts/$(distname).tar && ls -lh artifacts/$(distname).tar.zst
	$Q echo "Archive ready: artifacts/$(distname).tar.zst" | sed '1h; 1s/./=/g; 1p; 1x; $$p; $$x'
CLEANDIRS += artifacts/
.PHONY: dist

# == distcheck ==
# Build and test all release files from a fresh source tarball.
distcheck: dist
	@$(eval distname := imagewmark-$(version))
	$(QECHO) CHECK $(distname).tar.zst
	$Q T=$$(mktemp --tmpdir -d imagewmark-distcheck-XXXXXXXX) \
	&& trap 'rm -rf "$$T"' EXIT \
	&& tar xf artifacts/$(distname).tar.zst -C $$T \
	&& cd $$T/$(distname) \
	&& $(MAKE) all -j$$(nproc) \
	&& $(MAKE) check -j$$(nproc) \
	&& test "$$(./imagewmark --version)" = "ImageWMark $(version)" \
	&& $(MAKE) PREFIX=$$T/inst install \
	&& $(MAKE) PREFIX=$$T/inst installcheck \
	&& test "$$($$T/inst/bin/imagewmark --version)" = "ImageWMark $(version)" \
	&& test "$$(python3 $$T/inst/$(LIBEXEC)/src/imagewmark.py --version)" = "ImageWMark $(version)" \
	&& $(MAKE) PREFIX=$$T/inst uninstall \
	&& test ! -e $$T/inst/bin/imagewmark \
	&& test ! -e $$T/inst/$(LIBEXEC) \
	&& gzip -9c doc/imagewmark.1 > $(CURDIR)/artifacts/imagewmark.1.gz \
	&& cp -p doc/imagewmark-arch.html $(CURDIR)/artifacts/
	$Q cd artifacts/ \
	&& sha256sum $(distname).tar.zst ChangeLog imagewmark.1.gz imagewmark-arch.html > SHA256SUMS \
	&& sha256sum -c SHA256SUMS
	$Q echo "Distcheck ready: artifacts/$(distname).tar.zst" | sed '1h; 1s/./=/g; 1p; 1x; $$p; $$x'
.PHONY: distcheck

# == clean ==
clean:
	rm -f $(CLEANFILES)
	rm -f -r $(CLEANDIRS)

test:
	$(MAKE) -C tests/ $@
.PHONY: test

# == check-syntax ==
check-syntax:
	$(QECHO) CHECK 'Detect invalid print() statements'
	$Q { TCOLOR=--color=always ; tty -s <&1 || TCOLOR=; } \
	&& ( grep $$TCOLOR -nE '\bprint *\(' -r src/*.py || : )
.PHONY: check-syntax

# == check-formats ==
# Verify pixel format, alpha, CMYK and metadata handling of "imagewmark add"
tests/formats/check: imagewmark tests/formats/check-formats.sh tests/formats/check-metadata.py
	$(QCHECK)
	$Q tests/formats/check-formats.sh
	$(QOK)
.PHONY: tests/formats/check
check: tests/formats/check

# == check-wmops-rand ==
# The first wm_pattern bytes for the default key, must match on all hosts
tests/check-wmops-rand: cxx/wmops
	$(QCHECK)
	$Q cxx/wmops rand | grep -F '"wm_pattern": [210,108,168,236,168,44,179,248,13,230,108,154,208,28,21,153,' > /dev/null \
	  || { echo "$@: unexpected byte order from: cxx/wmops rand" >&2; false; }
.PHONY: tests/check-wmops-rand
check: tests/check-wmops-rand

# == check ==
FLAT_IMAGE_CHECKS := $(addprefix tests/check-flat-images-,black gray white)
$(FLAT_IMAGE_CHECKS): tests/check-flat-images-%: version.sh imagewmark cxx/wmops cxx/peaks2grid cxx/cornersync tests/check-flat-images.py
	$Q python3 tests/check-flat-images.py FlatImageTest.test_$*
	$(QOK)
tests/check-flat-images: $(FLAT_IMAGE_CHECKS)
.PHONY: tests/check-flat-images $(FLAT_IMAGE_CHECKS)
check: tests/check-flat-images

check: check-syntax
.PHONY: check

# == all ==
all: $(ALL_TARGETS)
# Must be last rule
