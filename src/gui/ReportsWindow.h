#pragma once
#include "ListWindow.h"

class ReportsWindow : public ListWindow
{
	public:
		ReportsWindow(Database& database, QWidget* parent);

		void Reload();

	private:
		ListWindow* details;
		void SaveReport();
		void OpenReport(const QString& key, const QString& period);
		void CompareReports();
};
