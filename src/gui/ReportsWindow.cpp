#include "ReportsWindow.h"
#include "ReportStore.h"
#include "UiControls.h"
#include "DialogButtons.h"
#include <QComboBox>
#include <QDateEdit>
#include <QSqlError>
#include <QTableWidget>

ReportsWindow::ReportsWindow(Database& database, QWidget* parent)
	: ListWindow(database,parent,"Сохранённые отчёты")
{
	QHBoxLayout* actions = new QHBoxLayout;
	layout->insertLayout(1,actions);
	Button(actions,"Сформировать отчёт",[this]() { Guard([this]() { SaveReport(); }); })->setObjectName("primary");
	Button(actions,"Открыть сохранённый",[this]() {
		Guard([this]() {
			int row = Selected();
			OpenReport(Key(row),Cell(row,2)+" — "+Cell(row,3)+" · "+Cell(row,6));
		});
	});
	Button(actions,"Сравнить отчёты",[this]() { Guard([this]() { CompareReports(); }); });
	actions->addStretch();
	details = new ListWindow(db,this,"Содержимое отчёта");
	layout->addWidget(details,1);
	details->hide();
	connect(table,&QTableWidget::itemSelectionChanged,this,[this]() { details->hide(); });
}

void ReportsWindow::Reload()
{
	details->hide();
	Load("reports");
}

void ReportsWindow::OpenReport(const QString& key, const QString& period)
{
	details->SetHeading("Отчёт за "+period);
	details->Load("reportRows",{{"key",key}});
	details->show();
}

void ReportsWindow::SaveReport()
{
	QDialog dialog(this);
	dialog.setWindowTitle("Внешние получатели за период");
	QFormLayout form(&dialog);
	QDateEdit first,last;
	for (QDateEdit* field : {&first,&last})
	{
		field->setDateRange(QDate(2000,1,1),QDate(2100,12,31));
		field->setDate(QDateTime::currentDateTimeUtc().date());
		field->setCalendarPopup(true);
		field->setDisplayFormat("dd.MM.yyyy");
	}
	QComboBox mode, orderBy;
	mode.addItems({"Все внешние","Требуют проверки","Высокий риск"});
	orderBy.addItems({"По времени","По убыванию риска"});
	form.addRow("Отбор",&mode);
	form.addRow("Порядок",&orderBy);
	form.addRow("С даты, UTC",&first);
	form.addRow("По дату включительно, UTC",&last);
	QLabel* error = ErrorLabel(form);
	DialogButtons(form,dialog);
	while (dialog.exec()==QDialog::Accepted)
	{
		if (first.date()>last.date())
		{
			error->setText("Начало периода позже окончания.");
			continue;
		}
		QSqlQuery result = ReportStore::Save(db,first.date(),last.date(),mode.currentIndex(),orderBy.currentIndex()==1);
		if (!result.next())
			throw DatabaseError("Не удалось прочитать результат сохранения.");
		QString key = result.value(0).toString();
		Load("reports");
		OpenReport(key,first.text()+" — "+last.text()+" · "+mode.currentText());
		return;
	}
}

void ReportsWindow::CompareReports()
{
	int row = Selected();
	if (Cell(row,5)!="2" || Cell(row,6)!="Все внешние")
		throw InputError("Выберите полный отчёт второй версии правил.");
	QString first = Key(row);
	QDialog dialog(this);
	dialog.setWindowTitle("Сравнение полных отчётов");
	QFormLayout form(&dialog);
	QComboBox second;
	QSqlQuery choices = db.Run("choices",{{"key",first}});
	while (choices.next())
	{
		QString text = choices.value(1).toString()+" — "+choices.value(2).toString();
		text += " · создан "+choices.value(3).toString()+" (UTC) · "+choices.value(4).toString();
		second.addItem(text,choices.value(0));
	}
	if (choices.lastError().isValid())
		throw DatabaseError("Не удалось прочитать список отчётов.");
	if (!second.count())
		throw InputError("Сначала сформируйте ещё один полный отчёт.");
	form.addRow("Первый период",new QLabel(Cell(row,2)+" — "+Cell(row,3)));
	form.addRow("Второй отчёт",&second);
	DialogButtons(form,dialog,"Сравнить");
	if (dialog.exec()!=QDialog::Accepted)
		return;

	QSqlQuery rows = ReportStore::Compare(db,first,second.currentData().toString());
	QStringList lines;
	int days = 0;
	int previousTotal = 0;
	int previousHigh = 0;
	while (rows.next())
	{
		int total = rows.value(2).toInt();
		int high = rows.value(3).toInt();
		if (!lines.isEmpty() && days!=rows.value(1).toInt())
			throw InputError("Выберите периоды одинаковой длительности.");
		lines << QString("%1 · внешних писем %2, высокого риска %3").arg(rows.value(0).toString()).arg(total).arg(high);
		if (lines.size()==2)
			lines << QString("Изменение · внешних писем %1, высокого риска %2").arg(total-previousTotal).arg(high-previousHigh);
		days = rows.value(1).toInt();
		previousTotal = total;
		previousHigh = high;
	}
	if (rows.lastError().isValid())
		throw DatabaseError("Не удалось прочитать результат сравнения.");
	if (lines.size()!=3)
		throw InputError("Отчёты недоступны. Обновите список.");
	QMessageBox::information(this,"Сравнение",lines.join("\n"));
}
