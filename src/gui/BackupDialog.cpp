#include "BackupDialog.h"
#include "Preview.h"
#include "DialogButtons.h"
#include <QBoxLayout>
#include <QComboBox>
#include <QDateTime>
#include <QFileDialog>
#include <QHeaderView>
#include <QJsonArray>
#include <QLineEdit>
#include <QTabWidget>
#include <QTableWidget>

BackupDialog::BackupDialog(Database& database, QWidget* parent)
	: QWidget(parent), service(database)
{
	folder = qEnvironmentVariable("BACKUP_DIR",QDir::homePath());
	QVBoxLayout* layout = new QVBoxLayout(this);
	layout->setContentsMargins(20,18,20,16);
	layout->setSpacing(12);
	QLabel* heading = new QLabel("Резервные копии");
	heading->setObjectName("pageTitle");
	layout->addWidget(heading);
	layout->addWidget(new QLabel("Копия содержит адреса и темы писем. Файл не зашифрован."));
	QPushButton* save = new QPushButton("Экспортировать резервную копию");
	QPushButton* load = new QPushButton("Импортировать резервную копию");
	QHBoxLayout* actions = new QHBoxLayout;
	save->setObjectName("primary");
	actions->addWidget(save);
	actions->addWidget(load);
	actions->addStretch();
	layout->addLayout(actions);
	status = new QLabel;
	status->setWordWrap(true);
	status->setTextFormat(Qt::PlainText);
	layout->addWidget(status);
	layout->addStretch();
	connect(save,&QPushButton::clicked,this,[this]() { Run(true); });
	connect(load,&QPushButton::clicked,this,[this]() { Run(false); });
}

void BackupDialog::Run(bool exporting)
{
	status->clear();
	status->setStyleSheet("");
	try
	{
		QString name = "corp-"+QDateTime::currentDateTimeUtc().toString("yyyyMMdd-HHmmss")+".json";
		QString path;
		if (exporting)
			path = QFileDialog::getSaveFileName(this,"Сохранить копию",folder+"/"+name,"Копии (*.json)",nullptr,QFileDialog::DontConfirmOverwrite | QFileDialog::DontUseNativeDialog);
		else
			path = QFileDialog::getOpenFileName(this,"Открыть копию",folder,"Копии (*.json)");
		if (path.isEmpty())
			return;
		if (exporting && !path.endsWith(".json"))
			path += ".json";
		if (qEnvironmentVariableIsSet("BACKUP_DIR") && QFileInfo(path).canonicalPath()!=QDir(folder).canonicalPath())
			throw InputError("Выберите папку /backups. Она доступна на компьютере в каталоге проекта.");
		if (exporting)
		{
			service.Export(path);
			status->setText("Сохранено в "+path);
		}
		else
			Import(service.Read(path));
	}
	catch (const AppError& error)
	{
		status->setStyleSheet("color:#b42336");
		status->setText(QString::fromUtf8(error.what()));
	}
}

void BackupDialog::Import(const QString& data)
{
	QString verified = service.Verify(data);
	QDialog dialog(this);
	dialog.setWindowTitle("Импорт копии");
	QFormLayout form(&dialog);
	QComboBox mode;
	mode.addItems({"Просмотреть в тестовой базе","Заменить рабочие данные"});
	QLineEdit password;
	password.setEchoMode(QLineEdit::Password);
	form.addRow("Действие",&mode);
	form.addRow("Пароль ИБ для просмотра",&password);
	connect(&mode,&QComboBox::currentIndexChanged,&password,[&](int index) {
		password.setEnabled(index==0);
	});
	DialogButtons(form,dialog,"Продолжить");
	if (dialog.exec()!=QDialog::Accepted)
		return;
	if (mode.currentIndex()==0)
	{
		View(verified,password.text());
		return;
	}
	if (!Confirm(this,"Заменить все рабочие данные, включая отчёты и журнал действий? Более новые записи останутся только в автоматически сохранённой копии.","Заменить"))
		return;
	QString path = folder+"/before-"+QDateTime::currentDateTimeUtc().toString("yyyyMMdd-HHmmss-zzz")+".json";
	service.Restore(data,path);
	status->setText("Данные восстановлены. Предыдущая версия сохранена в "+path);
}

static QString CopyCellText(const QString& field, const QJsonValue& value)
{
	QString text = value.toVariant().toString();
	if (field=="start_day" || field=="end_day")
	{
		QDate day = QDate::fromString(text,Qt::ISODate);
		if (day.isValid())
			return day.toString("dd.MM.yyyy");
	}
	if (field=="sent" || field=="decided" || field=="created" || field=="logged")
	{
		QDateTime time = QDateTime::fromString(text,Qt::ISODate);
		if (time.isValid())
		{
			if (field=="sent")
				return time.toUTC().toString("dd.MM.yyyy HH:mm");
			return time.toUTC().toString("dd.MM.yyyy HH:mm:ss");
		}
	}
	return text;
}

void BackupDialog::View(const QString& data, const QString& password)
{
	Preview preview;
	QJsonObject copy = preview.Load(data,password);
	QDialog dialog(this);
	dialog.setWindowTitle("Тестовая копия · только чтение");
	dialog.resize(940,510);
	QVBoxLayout layout(&dialog);
	QTabWidget tabs;
	layout.addWidget(&tabs);
	const QStringList names = {"accounts","requests","events","reports","report_rows","audit"};
	const QStringList titles = {"Сотрудники","Заявки","События","Отчёты","Строки отчётов","Действия"};
	QMap<QString,QString> labels = {
		{"login","Логин"},{"sender","Адрес"},{"author","Автор"},{"recipient","Получатель"},
		{"subject","Тема"},{"sent","Отправлено (UTC)"},{"status","Статус"},{"reviewer","Рассмотрел"},
		{"decided","Время решения (UTC)"},{"start_day","С даты"},{"end_day","По дату"},
		{"created","Создан (UTC)"},{"risk","Риск"},{"actor","Исполнитель"},{"action","Действие"},{"logged","Время (UTC)"}
	};
	for (int i=0; i<names.size(); ++i)
	{
		QJsonArray rows = copy.value(names[i]).toArray();
		QTableWidget* table = new QTableWidget;
		tabs.addTab(table,titles[i]+" ("+QString::number(rows.size())+")");
		table->setEditTriggers(QAbstractItemView::NoEditTriggers);
		if (rows.isEmpty())
			continue;
		QStringList keys, headers;
		for (const QString& key : rows.first().toObject().keys())
		{
			if (labels.contains(key))
			{
				keys << key;
				headers << labels[key];
			}
		}
		table->setColumnCount(keys.size());
		table->setHorizontalHeaderLabels(headers);
		table->setRowCount(rows.size());
		for (int row=0; row<rows.size(); ++row)
		{
			QJsonObject record = rows[row].toObject();
			for (int col=0; col<keys.size(); ++col)
			{
				QString text = CopyCellText(keys[col],record.value(keys[col]));
				table->setItem(row,col,new QTableWidgetItem(text));
			}
		}
		table->resizeColumnsToContents();
	}
	QPushButton close("Закрыть");
	layout.addWidget(&close);
	connect(&close,&QPushButton::clicked,&dialog,&QDialog::accept);
	dialog.exec();
}
