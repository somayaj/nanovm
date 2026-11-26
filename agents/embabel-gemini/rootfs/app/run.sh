#!/bin/sh
set -e
CMD="${EMBABEL_SHELL_COMMAND:-demo}"
export SPRING_SHELL_INTERACTIVE_ENABLED=false
exec /opt/java/bin/java -jar /app/application.jar "--spring.shell.command.${CMD}=true"
