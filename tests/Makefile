PYTHON ?= python3

test:
	@PYTHON=$(PYTHON) sh ./run-tests.sh

# overwrite the expected output in menus_correct/ with the current output;
# review the result with git diff before committing
regenerate:
	@PYTHON=$(PYTHON) REGENERATE=1 sh ./run-tests.sh

clean:
	rm -rf menus_test

.PHONY: test regenerate clean
