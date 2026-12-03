<?php
// Conexión PostgreSQL del servidor.
return [
 'host' => getenv('BRASA_DB_HOST') ?: '127.0.0.1',
 'port' => getenv('BRASA_DB_PORT') ?: '5432',
 'database' => getenv('BRASA_DB_NAME') ?: 'postgres',
 'user' => getenv('BRASA_DB_USER') ?: 'postgres',
 'password' => getenv('BRASA_DB_PASSWORD') ?: '',
];
