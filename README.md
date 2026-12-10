# Práctica 1: Servidor FTP seguro con ProFTPD + MySQL/MariaDB en AWS

**Autor:** Izan · 2º ASIR · Implantación de Aplicaciones Web (IAW)

Servidor FTP con **ProFTPD** desplegado en **AWS (EC2)**. Los usuarios se almacenan en una base de datos **MariaDB/MySQL** situada en una instancia independiente, están **enjaulados** en su directorio, se admite **acceso anónimo** de solo lectura y toda la conexión funciona en **modo seguro forzoso (FTPS/TLS)** con **modo pasivo** y puertos definidos.

---

## 1. Requisitos del enunciado

| Requisito | Cómo se cumple | Fichero |
|---|---|---|
| Virtualización en AWS | Dos instancias EC2 (servidor FTP y servidor de BD) en la misma VPC | [§3](#3-escenario-en-aws) |
| Conexiones anónimas | Bloque `<Anonymous>` de solo lectura | `proftpd.conf` |
| Modo pasivo y puertos | `PassivePorts 50000 50100` + `MasqueradeAddress` | `proftpd.conf` |
| Reglas de firewall | Security Groups (21, 50000-50100 y 3306 solo desde el FTP) | [§3.2](#32-security-groups) |
| Mensaje de bienvenida personalizado | `DisplayLogin` apuntando a `welcome.msg` | `proftpd.conf`, `welcome.msg` |
| Usuarios en base de datos | `mod_sql` + `mod_sql_mysql`, tabla `ftpusers` | `sql.conf`, `base_de_datos.sql` |
| Usuarios enjaulados | `DefaultRoot ~` | `proftpd.conf` |
| Servidor seguro de forma forzosa | `mod_tls` con `TLSRequired on` | `tls.conf` |

## 2. Contenido del repositorio

```
.
├── README.md            # Este manual
├── proftpd.conf         # Configuración principal (enjaulado, pasivo, anónimo, bienvenida)
├── sql.conf             # Autenticación de usuarios contra MariaDB
├── tls.conf             # Cifrado TLS obligatorio
├── welcome.msg          # Mensaje de bienvenida
└── base_de_datos.sql    # Creación de BD, tabla, usuario de BD y alta de usuarios
```

Todos los ficheros de configuración se copian a `/etc/proftpd/` en el servidor FTP.

## 3. Escenario en AWS

```
   Cliente FTPS ──21 + 50000-50100──►  EC2 "ftp"  (172.31.24.22, IP elástica)
                                            │  ProFTPD + mod_sql + mod_tls
                                            │  3306/tcp (red privada)
                                            ▼
                                       EC2 "db"   (172.31.18.7)
                                            MariaDB · base de datos ftpdb
```

### 3.1 Instancias

| Instancia | IP privada | Función |
|---|---|---|
| `ftp` | 172.31.24.22 | ProFTPD. Lleva una **IP elástica** para que la IP pública no cambie (necesario para el modo pasivo) |
| `db` | 172.31.18.7 | MariaDB con la base de datos de usuarios. Sin IP pública necesaria |

Ambas con Ubuntu Server 22.04 LTS.

### 3.2 Security Groups

**SG del servidor FTP**

| Puerto | Origen | Motivo |
|---|---|---|
| 22/tcp | Mi IP | Administración SSH |
| 21/tcp | 0.0.0.0/0 | Canal de control FTP/FTPS |
| 50000-50100/tcp | 0.0.0.0/0 | Canal de datos en modo pasivo |

**SG del servidor de BD**

| Puerto | Origen | Motivo |
|---|---|---|
| 22/tcp | Mi IP | Administración SSH |
| 3306/tcp | 172.31.24.22/32 | Solo el servidor FTP puede consultar la base de datos |

> El puerto 20 no hace falta: en modo pasivo es el cliente quien inicia la conexión de datos.

## 4. Servidor de base de datos (`db`)

### 4.1 Instalación y acceso remoto

```bash
sudo apt update && sudo apt install -y mariadb-server
```

Para que acepte conexiones desde el servidor FTP, en `/etc/mysql/mariadb.conf.d/50-server.cnf`:

```ini
bind-address = 172.31.18.7
```

```bash
sudo systemctl restart mariadb
```

### 4.2 Creación de la base de datos

Antes de ejecutar el script, sustituye los marcadores `HASH_DE_ANA` y `HASH_DE_LUIS` por hashes reales:

```bash
openssl passwd -6 'contraseña_de_ana'
openssl passwd -6 'contraseña_de_luis'
```

Después:

```bash
sudo mysql < base_de_datos.sql
```

El script realiza:

1. Crea la base de datos `ftpdb` (utf8mb4).
2. Crea la tabla `ftpusers` con `userid`, `passwd` (hash), `uid`, `gid`, `homedir`, `shell`, `enabled`, `login_count` y `last_login`.
3. Crea el usuario de BD `proftpd`, que **solo puede conectar desde 172.31.24.22** y solo tiene `SELECT, UPDATE` sobre `ftpdb.ftpusers` (mínimo privilegio; el `UPDATE` es para el contador de accesos).
4. Da de alta los usuarios `ana` y `luis`, con las contraseñas guardadas como **hash**, nunca en texto plano.

## 5. Servidor FTP (`ftp`)

### 5.1 Instalación

```bash
sudo apt update
sudo apt install -y proftpd-basic proftpd-mod-mysql openssl
```

Comprueba en `/etc/proftpd/modules.conf` que estas líneas están **sin comentar**:

```apache
LoadModule mod_sql.c
LoadModule mod_sql_mysql.c
LoadModule mod_tls.c
```

### 5.2 Usuario del sistema y directorios

Los usuarios virtuales de la BD usan uid/gid `2001`. Se crea el usuario del sistema que los respalda (sin shell) y los directorios:

```bash
sudo groupadd -g 2001 ftpgroup
sudo useradd  -u 2001 -g ftpgroup -d /srv/ftp -s /usr/sbin/nologin ftpuser
sudo mkdir -p /srv/ftp/ana /srv/ftp/luis /srv/ftp/anonimo
sudo chown -R ftpuser:ftpgroup /srv/ftp/ana /srv/ftp/luis
echo "Fichero de prueba anonimo" | sudo tee /srv/ftp/anonimo/publico.txt
```

El directorio anónimo queda como solo lectura para el resto de usuarios.

### 5.3 Certificado TLS

```bash
sudo mkdir -p /etc/proftpd/ssl
sudo openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
  -keyout /etc/proftpd/ssl/proftpd.key \
  -out    /etc/proftpd/ssl/proftpd.crt
sudo chmod 600 /etc/proftpd/ssl/proftpd.key
```

### 5.4 Ficheros de configuración

```bash
sudo cp proftpd.conf sql.conf tls.conf welcome.msg /etc/proftpd/
```

Edita `/etc/proftpd/proftpd.conf` y cambia `IP_PUBLICA_FTP` por la **IP elástica** de la instancia.

#### `proftpd.conf` (directivas clave)

| Directiva | Función |
|---|---|
| `DefaultRoot ~` | **Enjaula** a cada usuario en su directorio personal |
| `DisplayLogin /etc/proftpd/welcome.msg` | Mensaje de bienvenida personalizado |
| `AuthOrder mod_sql.c mod_auth_unix.c` | Autentica primero contra la BD; el sistema se usa para el usuario anónimo |
| `PassivePorts 50000 50100` | Rango de puertos del modo pasivo (el mismo que se abre en el Security Group) |
| `MasqueradeAddress` | IP pública anunciada al cliente en modo pasivo (imprescindible detrás de NAT en AWS) |
| `MaxLoginAttempts 3` | Limita los intentos de login |
| `<Anonymous /srv/ftp/anonimo>` | Acceso anónimo con `anonymous`/`ftp`, solo lectura (`DenyAll` en `WRITE`) y máximo 10 clientes |
| `Include sql.conf` / `tls.conf` | Carga la autenticación SQL y el cifrado TLS |

#### `sql.conf`

- `SQLConnectInfo ftpdb@172.31.18.7:3306 proftpd <clave>`: conexión al servidor de BD por la red privada.
- `SQLAuthTypes Crypt`: valida el hash generado con `openssl passwd`.
- `SQLUserInfo ftpusers userid passwd uid gid homedir shell`: mapea las columnas de la tabla.
- `SQLUserWhereClause "enabled = 1"`: un usuario con `enabled = 0` no puede entrar.
- `SQLNamedQuery` + `SQLLog PASS`: tras cada login correcto actualiza `login_count` y `last_login`.

#### `tls.conf`

- `TLSProtocol TLSv1.2 TLSv1.3`: solo protocolos seguros.
- `TLSRequired on`: **modo seguro forzoso**. El servidor rechaza cualquier conexión sin cifrar (control y datos), también la anónima.
- `TLSOptions NoSessionReuseRequired`: compatibilidad con clientes como FileZilla.

### 5.5 Arranque

```bash
sudo proftpd -t                  # comprobar sintaxis
sudo systemctl restart proftpd
sudo systemctl enable proftpd
```

## 6. Pruebas

Cliente: FileZilla (protocolo *FTP – Requerir FTP explícito sobre TLS*) y `lftp`.

| Prueba | Resultado esperado |
|---|---|
| Login de `ana` con FTPS explícito | Acceso correcto y se muestra el mensaje de bienvenida |
| Conexión FTP **sin** cifrar | Rechazada: el servidor exige TLS |
| `cd /` o `cd ..` estando como `ana` | No sale de `/srv/ftp/ana` (enjaulado) |
| Login `anonymous` (cualquier contraseña) | Entra a `/srv/ftp/anonimo` en solo lectura |
| Subir un fichero como anónimo | Denegado |
| Listar/descargar en modo pasivo | Funciona usando puertos 50000-50100 |
| Login con usuario con `enabled = 0` | Rechazado |

Ejemplos con `lftp`:

```bash
# Usuario de la BD
lftp -u ana -e "set ftp:ssl-force true; set ssl:verify-certificate no" IP_ELASTICA

# Anónimo
lftp -u anonymous,x -e "set ftp:ssl-force true; set ssl:verify-certificate no" IP_ELASTICA
```

Comprobar en la BD que se registran los accesos:

```sql
SELECT userid, login_count, last_login FROM ftpusers;
```

> Capturas de pantalla de las pruebas: ver carpeta `img/` (añadir).

## 7. Solución de problemas

| Síntoma | Causa probable | Solución |
|---|---|---|
| Conecta pero se cuelga al listar | Puertos pasivos cerrados o `MasqueradeAddress` incorrecta | Revisar el Security Group y la IP elástica |
| `530 Login incorrect` | Hash incorrecto, BD inaccesible o usuario deshabilitado | Revisar `/var/log/proftpd/sql.log` |
| No conecta con la BD | `bind-address` o Security Group de la BD | Probar `mysql -h 172.31.18.7 -u proftpd -p` desde el FTP |
| Error de certificado | Certificado autofirmado | Aceptarlo en el cliente |
| El servicio no arranca | Error de sintaxis o módulo sin cargar | `sudo proftpd -t` y revisar `modules.conf` |

Logs: `/var/log/proftpd/proftpd.log`, `sql.log`, `tls.log` y `xferlog`.

## 8. Seguridad

- Contraseñas almacenadas como hash SHA-512 (`openssl passwd -6`).
- Usuario de BD con permisos mínimos, restringido por IP al servidor FTP.
- Base de datos accesible solo desde la red privada y solo desde el servidor FTP.
- Usuarios sin shell (`/bin/false`) y enjaulados.
- Anónimo en solo lectura.
- TLS 1.2/1.3 obligatorio.
- Las claves de ejemplo de este repositorio son solo para la práctica; en un entorno real no se suben contraseñas ni claves privadas.

## 9. Referencias

- ProFTPD: http://www.proftpd.org/docs/
- `mod_sql`: http://www.proftpd.org/docs/contrib/mod_sql.html
- `mod_tls`: http://www.proftpd.org/docs/contrib/mod_tls.html
