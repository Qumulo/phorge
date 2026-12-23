#!/bin/sh
# Run the daemons in the foreground. phd shuts down gracefully on SIGINT, but
# containers are stopped with SIGTERM or the image's STOPSIGNAL, SIGQUIT.
exec dumb-init --rewrite 15:2 --rewrite 3:2 -- \
  /phorge/phorge/bin/phd start --foreground "$@"
