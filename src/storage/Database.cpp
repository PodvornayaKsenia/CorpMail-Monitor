#include "Database.h"
#include <QFile>
#include <QCoreApplication>
#include <QRegularExpression>
#include <QSqlError>


Database::Database()
	: connection(QSqlDatabase::addDatabase("QPSQL"))
{
	connection.setHostName(qEnvironmentVariable("PGHOST","db"));
	connection.setPort(qEnvironmentVariable("PGPORT","5432").toInt());
	connection.setDatabaseName("corp");
	connection.setConnectOptions("connect_timeout=4");
}

void Database::Open(const QString& name, const QString& password)
{
	connection.close();
	login.clear();
	security = false;
	admin = false;
	if (!connection.isValid())
		throw DatabaseError("Отсутствует драйвер Qt QPSQL.");
	if (!QRegularExpression("^[a-z][a-z0-9_]{0,30}$").match(name).hasMatch() || password.isEmpty())
		throw DatabaseError("Проверьте логин и пароль.");
	if (!connection.open(name,password))
	{
		QString reason = connection.lastError().databaseText();
		if (reason.contains("password authentication failed") || reason.contains("парол",Qt::CaseInsensitive))
			throw DatabaseError("Неверный логин или пароль.");
		throw DatabaseError("Вход не выполнен. Проверьте доступность базы и данные входа.");
	}
	QSqlQuery session = Run("session");
	if (!session.next())
	{
		connection.close();
		throw DatabaseError("Учётной записи не назначена роль приложения.");
	}
	login = session.value(0).toString();
	security = session.value(1).toBool();
	admin = session.value(2).toBool();
}

QSqlQuery Database::Run(const QString& file, const QVariantMap& values) const
{
	QFile source(QCoreApplication::applicationDirPath()+"/sql/" + file + ".sql");
	if (!source.open(QIODevice::ReadOnly))
		throw DatabaseError("Файл запроса отсутствует: " + file);
	QByteArray bytes = source.readAll();
	if (source.error()!=QFileDevice::NoError || bytes.trimmed().isEmpty())
		throw DatabaseError("Не удалось прочитать файл запроса: "+file);
	QString command = QString::fromUtf8(bytes);
	source.close();
	QSqlQuery query(connection);
	if (!query.prepare(command))
		throw DatabaseError("Не удалось подготовить запрос. Проверьте соединение и версию схемы.");
	for (QVariantMap::const_iterator it = values.begin(); it != values.end(); ++it)
		query.bindValue(":" + it.key(),it.value());
	if (query.exec())
		return query;

	QString code = query.lastError().nativeErrorCode();
	if (code.contains("P0003") || code.contains("22P02"))
		throw DatabaseError("Копия повреждена или создана с другим ключом.");
	if (code.contains("57014") || code.contains("55P03")) throw TimeoutError("Истекло время выполнения или ожидания блокировки.");
	if (code.contains("P0002"))
		throw DatabaseError("Запись изменилась или уже обработана. Обновите список.");
	if (code.contains("42501"))
		throw DatabaseError("Недостаточно прав для этой операции.");
	if (code.startsWith("22") || code.startsWith("23"))
		throw DatabaseError("Проверьте введённые поля, длину текста и диапазон значений.");
	throw DatabaseError("Операция не подтверждена. Проверьте подключение и обновите список перед повтором.");
}
