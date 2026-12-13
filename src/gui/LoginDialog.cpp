#include "LoginDialog.h"
#include <QCheckBox>
#include <QDialog>
#include <QDialogButtonBox>
#include <QFormLayout>
#include <QLabel>
#include <QLineEdit>
#include <QPushButton>

bool Login(Database& db)
{
	QDialog dialog;
	dialog.setWindowTitle("CorpMail Monitor — вход");
	dialog.setMinimumWidth(420);
	QFormLayout form(&dialog);
	form.setContentsMargins(26,22,26,22);
	form.setVerticalSpacing(12);
	QLineEdit login, password;
	login.setMaxLength(31);
	password.setMaxLength(128);
	password.setEchoMode(QLineEdit::Password);
	QLabel message;
	message.setStyleSheet("color:#b42336");
	message.setWordWrap(true);
	QDialogButtonBox buttons(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
	buttons.button(QDialogButtonBox::Ok)->setText("Войти");
	buttons.button(QDialogButtonBox::Cancel)->setText("Отмена");
	form.addRow("Имя пользователя", &login);
	form.addRow("Пароль", &password);
	QCheckBox show("Показать пароль");
	form.addRow("",&show);
	QObject::connect(&show,&QCheckBox::toggled,&password,[&](bool visible) {
		password.setEchoMode(visible ? QLineEdit::Normal : QLineEdit::Password);
	});
	form.addRow(&message);
	form.addRow(&buttons);
	QObject::connect(&buttons,&QDialogButtonBox::rejected,&dialog,&QDialog::reject);
	QObject::connect(&buttons,&QDialogButtonBox::accepted,&dialog,[&]() {
		try
		{
			db.Open(login.text(),password.text());
			password.clear();
			dialog.accept();
		}
		catch (const AppError& error)
		{
			message.setText(QString::fromUtf8(error.what()));
			password.clear();
			show.setChecked(false);
			password.setFocus();
		}
	});
	return dialog.exec()==QDialog::Accepted;
}
