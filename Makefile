.PHONY: all install clean

PREFIX ?= $(HOME)/.local
BINARY := .build/thankyou

all: $(BINARY)

$(BINARY): Sources/main.swift
	mkdir -p .build
	swiftc -O Sources/main.swift -o $(BINARY)

install: $(BINARY)
	install -d "$(DESTDIR)$(PREFIX)/bin"
	install -m 755 $(BINARY) "$(DESTDIR)$(PREFIX)/bin/thankyou"

clean:
	rm -f $(BINARY)
