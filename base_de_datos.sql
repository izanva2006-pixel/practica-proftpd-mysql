-- Práctica ProFTPD + MySQL/MariaDB en AWS
-- Servidor BD: 172.31.18.7  |  Servidor FTP: 172.31.24.22

-- 1. Base de datos
CREATE DATABASE ftpdb CHARACTER SET utf8mb4;
USE ftpdb;

-- 2. Tabla de usuarios virtuales
CREATE TABLE ftpusers (
 id INT AUTO_INCREMENT PRIMARY KEY,
 userid VARCHAR(32) NOT NULL UNIQUE,
 passwd VARCHAR(128) NOT NULL,
 uid INT NOT NULL DEFAULT 2001,
 gid INT NOT NULL DEFAULT 2001,
 homedir VARCHAR(255) NOT NULL,
 shell VARCHAR(32) NOT NULL DEFAULT '/bin/false',
 enabled TINYINT(1) NOT NULL DEFAULT 1,
 login_count INT NOT NULL DEFAULT 0,
 last_login DATETIME NULL
);

-- 3. Usuario de BD: solo puede conectar desde el servidor FTP
CREATE USER 'proftpd'@'172.31.24.22' IDENTIFIED BY 'ClaveBD_Segura1';
GRANT SELECT, UPDATE ON ftpdb.ftpusers TO 'proftpd'@'172.31.24.22';
FLUSH PRIVILEGES;

-- 4. Alta de usuarios (hash generado con: openssl passwd -6 'contraseña')
INSERT INTO ftpusers (userid, passwd, homedir) VALUES
 ('ana',  '$6$HASH_DE_ANA',  '/srv/ftp/ana'),
 ('luis', '$6$HASH_DE_LUIS', '/srv/ftp/luis');

-- 5. Comprobaciones
SELECT id, userid, homedir, enabled FROM ftpusers;
SELECT userid, login_count, last_login FROM ftpusers;
