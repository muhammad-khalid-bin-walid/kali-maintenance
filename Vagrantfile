# -*- mode: ruby -*-
# vi: set ft=ruby :
#
# Kali Maintenance — Vagrant test environment
# vagrant up
# vagrant ssh
# cd /vagrant && make test

Vagrant.configure("2") do |config|
  config.vm.box = "kalilinux/rolling"
  config.vm.hostname = "kali-maintenance-test"

  config.vm.provider "virtualbox" do |vb|
    vb.memory = "2048"
    vb.cpus = 2
    vb.name = "kali-maintenance-test"
  end

  config.vm.synced_folder ".", "/vagrant", type: "virtualbox"

  config.vm.provision "shell", inline: <<-SHELL
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y bats bats-assert bats-file shellcheck
    cd /vagrant
    make install
    echo "Provisioning complete. Run: make lint && make test"
  SHELL
end
