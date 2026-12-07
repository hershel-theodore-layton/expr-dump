FROM hersheltheodorelayton/hhvm-full:26.12.07

WORKDIR /mnt/project

COPY . .
COPY .hhconfig /etc/hh.conf
CMD composer update && \
    vendor/bin/pha-linters-server.sh -s -e
