class PostgresConfig {
  const PostgresConfig({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.useSsl,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final bool useSsl;

  static PostgresConfig fromEnvironment() {
    const dbHost = String.fromEnvironment('DB_HOST');
    const pgHost = String.fromEnvironment('PG_HOST');
    const dbPort = String.fromEnvironment('DB_PORT');
    const pgPort = String.fromEnvironment('PG_PORT');
    const dbDatabase = String.fromEnvironment('DB_DATABASE');
    const pgDatabase = String.fromEnvironment('PG_DATABASE');
    const dbUsername = String.fromEnvironment('DB_USERNAME');
    const pgUsername = String.fromEnvironment('PG_USER');
    const dbPassword = String.fromEnvironment('DB_PASSWORD');
    const pgPassword = String.fromEnvironment('PG_PASSWORD');
    const dbSsl = String.fromEnvironment('DB_SSL');
    const pgSsl = String.fromEnvironment('PG_SSL');

    return PostgresConfig(
      host: dbHost.isNotEmpty
          ? dbHost
//          : (pgHost.isNotEmpty ? pgHost : '10.10.100.86'),
          : (pgHost.isNotEmpty ? pgHost : '172.65.10.52'),
      port: int.tryParse(
            dbPort.isNotEmpty ? dbPort : (pgPort.isNotEmpty ? pgPort : '5432'),
          ) ??
          5432,
      database: dbDatabase.isNotEmpty
          ? dbDatabase
          : (pgDatabase.isNotEmpty ? pgDatabase : 'bolipost'),
      username: dbUsername.isNotEmpty
          ? dbUsername
          : (pgUsername.isNotEmpty ? pgUsername : 'postgres'),
      password: dbPassword.isNotEmpty
          ? dbPassword
          : (pgPassword.isNotEmpty ? pgPassword : 'Correos.2022'),
      useSsl: (dbSsl.isNotEmpty ? dbSsl : (pgSsl.isNotEmpty ? pgSsl : 'false'))
              .toLowerCase() ==
          'true',
    );
  }
}
