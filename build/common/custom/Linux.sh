#!/bin/bash

function install_golang
{
    # the latest stable release, unless a version is given (ex: 1.26.2)
    if [[ -n $1 ]]
    then
        version=go$1
    else
        version=$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -1)
        [[ $version =~ ^go[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || {
            echo "can not get the latest golang version: '$version'"
            exit 1
        }
    fi
    url=https://dl.google.com/go/${version}.linux-amd64.tar.gz

    echo "Installing golang $version"

    basedir=/root/god-${version#go}
    [[ ! -d $basedir ]] && {
        echo mkdir $basedir
        mkdir $basedir || exit 1

        echo "download $url"
        curl -fsSL -o /tmp/$version.tar.gz $url || exit 1
        sha256=$(curl -fsSL $url.sha256) || exit 1
        echo "$sha256  /tmp/$version.tar.gz" | sha256sum -c - || exit 1

        echo "extract to $basedir"
        tar xzf /tmp/$version.tar.gz -C $basedir || exit 1
        rm -f /tmp/$version.tar.gz

        echo "installing go and gofmt to /usr/bin"
        ln -sf $basedir/go/bin/go /usr/bin/go || exit 1
        ln -sf $basedir/go/bin/gofmt /usr/bin/gofmt || exit 1
    }

    /usr/bin/go version
}

[[ -x /opt/archives/docker/docker.restore.sh ]] && {
	echo "Loading Docker/Podman images"
	/opt/archives/docker/docker.restore.sh
}

[[ ! -d /var/log/journal ]] && {
	echo "Enabling journald persistency"
        mkdir -p /var/log/journal
}

install_golang
