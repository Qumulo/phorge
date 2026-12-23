<?php

// Settings come from /etc/phorge/config.json. Each file in
// /etc/phorge/secrets/ holds the value of the setting it is named after, for
// example "mysql.pass".

$config = array();

$path = '/etc/phorge/config.json';
if (Filesystem::pathExists($path)) {
  $config = phutil_json_decode(Filesystem::readFile($path));
}

foreach (glob('/etc/phorge/secrets/*') as $path) {
  $config[basename($path)] = rtrim(Filesystem::readFile($path), "\r\n");
}

return $config;
