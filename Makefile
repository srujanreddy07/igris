SHELL := /bin/bash
.DEFAULT_GOAL := app
.PHONY: app test check render benchmark universal install start update release source audit ci control

ci: check universal
	.build/checks --render
	bash Tools/roundtrip.sh

control: audit app
	bash Tools/control.sh

app:
	bash Tools/build.sh app

test:
	bash Tools/build.sh test

check: audit test app
	bash Tools/verify.sh .build/local/Igris.app local
	bash Tools/policy-tests.sh
	bash Tools/sandbox-test.sh

benchmark:
	bash Tools/build.sh benchmark

render:
	bash Tools/build.sh render

universal:
	bash Tools/build.sh universal
	bash Tools/verify.sh .build/universal/Igris.app universal

install: check
	bash Tools/install.sh

start: install
	open "$(HOME)/Applications/Igris.app"

update: check
	bash Tools/update-local.sh

release:
	bash Tools/release.sh

source:
	bash Tools/source.sh

audit:
	bash Tools/audit.sh
