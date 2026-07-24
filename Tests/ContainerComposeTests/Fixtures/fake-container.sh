#!/bin/sh
if [ "$1" = "image" ] && [ "$2" = "save" ] && [ "$3" = "--output" ]; then
  /usr/bin/tar -cf "$4" --files-from /dev/null
  exit 0
fi
exit 64
