<?php

// Show the smoke test what PHP was told about the request.
header('X-Test-Https: '.($_SERVER['HTTPS'] ?? 'unset'));
header('X-Test-Remote-Addr: '.($_SERVER['REMOTE_ADDR'] ?? 'unset'));
