#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QSettings>
#include <QDirIterator>
#include <QFileInfo>
#include <QStandardPaths>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QProcess>
#include <QFile>
#include <QSaveFile>
#include <QRegularExpression>
#include <QVariantList>
#include <QVariantMap>
#include <QStringList>
#include <QSet>
#include <QTextStream>
#include <QDir>
#include <QLocale>
#include <QDateTime>
#include <QTimer>
#include <algorithm>

namespace {

// Letters and digits only, lower case, so "Mission Center" and "missioncenter"
// compare equal when a window class is matched against a desktop entry.
QString normalise(const QString &text)
{
    QString out;
    out.reserve(text.size());
    for (const QChar character : text) {
        if (character.isLetterOrNumber()) out.append(character.toLower());
    }
    return out;
}

// A shell wrapper in Exec (omarchy-launch-browser, chatgpt-wayland, obs-memory)
// says nothing about the window class, so a class is guessed from binaries only.
bool isBinary(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return false;
    return file.read(4) == QByteArray("\x7f" "ELF", 4);
}

// First word of Exec without quotes and field codes: /usr/bin/btop %U -> btop.
QString commandBase(const QString &command)
{
    QString token = command.trimmed().section(' ', 0, 0);
    token.remove('"').remove('\'');
    return QFileInfo(token).fileName();
}

// Window classes of everything Hyprland has open right now.
QStringList hyprlandClasses()
{
    QProcess process;
    process.start("hyprctl", {"-j", "clients"});
    if (!process.waitForFinished(3000) || process.exitCode() != 0) return {};

    QStringList classes;
    const auto clients = QJsonDocument::fromJson(process.readAllStandardOutput()).array();
    for (const auto &value : clients) {
        const auto client = value.toObject();
        for (const char *key : {"class", "initialClass"}) {
            const QString name = client.value(QLatin1String(key)).toString();
            if (!name.isEmpty() && !classes.contains(name)) classes.append(name);
        }
    }
    return classes;
}

// Lua table literal of Hyprland regexes, escaped exactly once.
QByteArray luaList(const QStringList &classes)
{
    QStringList quoted;
    for (const auto &name : classes) {
        const QByteArray json = QJsonDocument(QJsonArray{QRegularExpression::escape(name)}).toJson(QJsonDocument::Compact);
        quoted.append(QString::fromUtf8(json.mid(1, json.size() - 2)));
    }
    return "{" + quoted.join(",").toUtf8() + "}";
}

} // namespace

class Backend : public QObject {
 Q_OBJECT
 Q_PROPERTY(QVariantList apps READ apps NOTIFY changed)
 Q_PROPERTY(QVariantList windows READ windows NOTIFY windowsChanged)
 Q_PROPERTY(QString message READ message NOTIFY changed)
 Q_PROPERTY(bool picking READ picking NOTIFY changed)
 public:
 explicit Backend(QObject *p=nullptr):QObject(p){load();}
 QVariantList apps() const{return rows;} QVariantList windows() const{return wins;} QString message() const{return msg;}
 bool picking() const{return polling;}

 Q_INVOKABLE void setChecked(int i,bool checked){
  if(i<0||i>=rows.size())return;
  auto m=rows[i].toMap();m["checked"]=checked;rows[i]=m;msg.clear();emit changed();
 }

 Q_INVOKABLE void setBackspace(int i,bool on){
  if(i<0||i>=rows.size())return;
  auto m=rows[i].toMap();m["backspace"]=on;rows[i]=m;msg.clear();emit changed();
 }

 // A window chosen by hand beats every guess: the class is remembered as manual
 // so a later live detection never overwrites it.
 Q_INVOKABLE void setWindow(int i,int w){
  if(i<0||i>=rows.size()||w<0||w>=wins.size())return;
  auto m=rows[i].toMap();
  m["className"]=wins[w].toMap().value("className");
  m["manual"]=true;m["guessed"]=false;rows[i]=m;msg.clear();emit changed();
 }

 Q_INVOKABLE void refreshWindows(){
  wins.clear();QProcess p;p.start("hyprctl",{"-j","clients"});
  if(!p.waitForFinished(3000)||p.exitCode()!=0){msg=tr("Не удалось получить список окон Hyprland.");emit changed();emit windowsChanged();return;}
  for(auto v:QJsonDocument::fromJson(p.readAllStandardOutput()).array()){
   auto o=v.toObject();auto cls=o.value("class").toString();
   if(!cls.isEmpty())wins.append(QVariantMap{{"className",cls},{"label",o.value("title").toString()+" — "+cls}});
  }
  emit windowsChanged();
 }

 // Desktop entries rarely name their window class: StartupWMClass is missing in
 // most of them. Match what is actually open instead: the class, the Exec binary
 // and the display name are compared with every class Hyprland reports.
 Q_INVOKABLE void detect(){
  const QStringList classes = hyprlandClasses();
  if(classes.isEmpty())return;
  bool touched=false;
  for(int i=0;i<rows.size();++i){
   auto m=rows[i].toMap();
   if(m.value("manual").toBool())continue;
   const QString current=m.value("className").toString();
   if(!current.isEmpty()&&!m.value("guessed").toBool())continue;
   const QString hit=matchClass(m,classes);
   if(hit.isEmpty()||hit==current)continue;
   m["className"]=hit;m["guessed"]=false;rows[i]=m;touched=true;
  }
  if(touched)emit changed();
 }

 // Picking an app: after the button, the next focused window decides which bar
 // toggles. The class comes from that window itself, no desktop entry involved.
 // Hyprland moves focus on hover, so a window only counts after the pointer has
 // rested on it: a window crossed on the way to the target is ignored.
 Q_INVOKABLE void pick(){
  if(polling){stopPicking();msg.clear();emit changed();return;}
  polling=true;pickCandidate.clear();pickSince=0;
  pickDeadline=QDateTime::currentMSecsSinceEpoch()+15000;
  msg=tr("Ткните в нужное окно: полоса у него включится или выключится.");
  if(!poll){poll=new QTimer(this);poll->setInterval(150);connect(poll,&QTimer::timeout,this,&Backend::pollFocused);}
  poll->start();emit changed();
 }

 Q_INVOKABLE void apply(){
  QJsonObject saved;QStringList bars,backspaces,unresolved;
  for(const auto &v:rows){
   auto m=v.toMap();
   const QString className=m.value("className").toString();
   const bool bar=m.value("checked").toBool(),backspace=m.value("backspace").toBool();
   // One unresolved entry must not block the rest: it is reported after the
   // rules that can be written have been written.
   if((bar||backspace)&&className.isEmpty())unresolved.append(m.value("name").toString());
   if(bar&&!className.isEmpty()&&!bars.contains(className))bars.append(className);
   if(backspace&&!className.isEmpty()&&!backspaces.contains(className))backspaces.append(className);
   saved.insert(m.value("id").toString(),QJsonObject{{"checked",bar},{"backspace",backspace},{"className",className},{"manual",m.value("manual").toBool()},{"guessed",m.value("guessed").toBool()}});
  }

  QFile tmpl(":/hyprbars.lua");if(!tmpl.open(QIODevice::ReadOnly)){msg=tr("Не найден шаблон правил.");emit changed();return;}
  QByteArray rules=tmpl.readAll();
  rules.replace("@SELECTED@",luaList(bars));
  rules.replace("@BACKSPACE@",luaList(backspaces));

  QString state=qEnvironmentVariable("XDG_STATE_HOME",QDir::homePath()+"/.local/state");QString configDir=qEnvironmentVariable("XDG_CONFIG_HOME",QDir::homePath()+"/.config")+"/hypr";QString settingsDir=state+"/titlebars";
  if(!QDir().mkpath(configDir)||!QDir().mkpath(settingsDir)){msg=tr("Не удалось создать каталог настроек.");emit changed();return;}
  QString rulesPath=configDir+"/window-titlebars-config.lua", dataPath=settingsDir+"/apps.json";
  QFile old(rulesPath);bool existed=old.open(QIODevice::ReadOnly);QByteArray previous=old.readAll();old.close();
  QSaveFile out(rulesPath);if(!out.open(QIODevice::WriteOnly)||out.write(rules)!=rules.size()||!out.commit()){msg=tr("Не удалось записать правила окон.");emit changed();return;}
  QProcess reload;reload.start("hyprctl",{"reload"});bool ok=reload.waitForFinished(8000)&&reload.exitCode()==0;
  QProcess errors;errors.start("hyprctl",{"configerrors"});ok=ok&&errors.waitForFinished(5000)&&errors.exitCode()==0&&errors.readAllStandardOutput().trimmed().isEmpty();
  if(!ok){if(existed){QSaveFile restore(rulesPath);if(restore.open(QIODevice::WriteOnly)){restore.write(previous);restore.commit();}}else QFile::remove(rulesPath);QProcess::execute("hyprctl",{"reload"});msg=tr("Не удалось применить правила. Предыдущие правила восстановлены.");emit changed();return;}
  QSaveFile data(dataPath);QByteArray bytes=QJsonDocument(saved).toJson();if(!data.open(QIODevice::WriteOnly)||data.write(bytes)!=bytes.size()||!data.commit()){msg=tr("Правила применены, но сохранить выбор не удалось.");emit changed();return;}
  msg=unresolved.isEmpty()
    ? tr("Настройки применены.")
    : tr("Настройки применены. Класс окна не определён для: %1 — запустите приложение и нажмите «Определить классы».").arg(unresolved.join(QStringLiteral(", ")));
  emit changed();
 }

 signals:void changed();void windowsChanged();
 private:
 QVariantList rows,wins;QString msg;
 QTimer *poll=nullptr;bool polling=false;QString pickCandidate;qint64 pickSince=0,pickDeadline=0;

 void stopPicking(){if(poll)poll->stop();polling=false;pickCandidate.clear();}

 void pollFocused(){
  const qint64 now=QDateTime::currentMSecsSinceEpoch();
  if(now>pickDeadline){stopPicking();msg=tr("Окно не выбрано.");emit changed();return;}
  QProcess p;p.start("hyprctl",{"-j","activewindow"});
  QString className;
  if(p.waitForFinished(1500)&&p.exitCode()==0)className=QJsonDocument::fromJson(p.readAllStandardOutput()).object().value("class").toString();
  if(className.isEmpty()||className=="titlebars"){pickCandidate.clear();return;}
  if(className!=pickCandidate){pickCandidate=className;pickSince=now;return;}
  if(now-pickSince<500)return;
  stopPicking();
  toggleClass(className);
 }

 void toggleClass(const QString &className){
  int index=-1;
  for(int i=0;i<rows.size();++i)if(rows[i].toMap().value("className").toString()==className){index=i;break;}
  bool enabling=true;
  if(index<0){
   rows.append(QVariantMap{{"id","class:"+className},{"name",className},{"execBase",QString()},{"className",className},
    {"checked",true},{"backspace",false},{"manual",true},{"guessed",false}});
   sortRows();
  } else {
   auto m=rows[index].toMap();enabling=!m.value("checked").toBool();m["checked"]=enabling;rows[index]=m;
  }
  apply();
  if(msg.startsWith(QStringLiteral("Настройки применены")))
   msg=tr("Класс %1: полоса %2.").arg(className,enabling?tr("включена"):tr("выключена"));
  emit changed();
 }

 static bool byName(const QVariant &a,const QVariant &b){
  return QString::localeAwareCompare(a.toMap().value("name").toString(),b.toMap().value("name").toString())<0;
 }
 void sortRows(){std::sort(rows.begin(),rows.end(),byName);}

 static QString matchClass(const QVariantMap &row,const QStringList &classes){
  QString stem=row.value("id").toString();if(stem.endsWith(".desktop"))stem.chop(8);
  const QString binary=row.value("execBase").toString();
  const QString name=normalise(row.value("name").toString());
  for(const auto &candidate:classes){
   const QString lower=candidate.toLower();
   if(lower==stem.toLower()||lower==binary.toLower()||normalise(candidate)==name)return candidate;
  }
  return QString();
 }

 void load(){
  QString state=qEnvironmentVariable("XDG_STATE_HOME",QDir::homePath()+"/.local/state");
  QFile f(state+"/titlebars/apps.json");QJsonObject saved;
  if(f.open(QIODevice::ReadOnly))saved=QJsonDocument::fromJson(f.readAll()).object();
  QSet<QString> seen;
  auto dirs=QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
  for(const auto &dir:dirs){
   QDirIterator it(dir,{"*.desktop"},QDir::Files,QDirIterator::Subdirectories);
   while(it.hasNext()){
    QString path=it.next();QString id=QDir(dir).relativeFilePath(path).replace('/','-');
    if(seen.contains(id))continue;seen.insert(id);
    QSettings d(path,QSettings::IniFormat);d.beginGroup("Desktop Entry");
    if(d.value("Type").toString()!="Application"||d.value("NoDisplay").toBool()||d.value("Hidden").toBool())continue;
    // A terminal program has no window of its own: it lives in the terminal's one.
    if(d.value("Terminal").toBool())continue;
    QString name=d.value("Name["+QLocale().name()+"]",d.value("Name")).toString();
    if(name.isEmpty())continue;
    const QString execBase=commandBase(d.value("Exec").toString());
    auto prior=saved.value(id).toObject();
    QString className=prior.value("className").toString();
    bool manual=prior.value("manual").toBool(),guessed=prior.value("guessed").toBool();
    if(className.isEmpty()){
     className=d.value("StartupWMClass").toString();
     manual=!className.isEmpty();
    }
    if(className.isEmpty()&&!execBase.isEmpty()){
     const QString binary=QStandardPaths::findExecutable(execBase);
     if(isBinary(binary)){className=execBase;guessed=true;}
    }
    rows.append(QVariantMap{{"id",id},{"name",name},{"execBase",execBase},{"className",className},
     {"checked",prior.value("checked").toBool()},{"backspace",prior.value("backspace").toBool()},
     {"manual",manual},{"guessed",guessed}});
   }
  }
  // Classes picked from a window are not tied to a desktop entry: they come back
  // as their own rows, named by the class itself.
  for(auto it=saved.begin();it!=saved.end();++it){
   if(!it.key().startsWith(QStringLiteral("class:")))continue;
   const auto prior=it.value().toObject();
   const QString className=prior.value("className").toString();
   if(className.isEmpty())continue;
   rows.append(QVariantMap{{"id",it.key()},{"name",className},{"execBase",QString()},{"className",className},
    {"checked",prior.value("checked").toBool()},{"backspace",prior.value("backspace").toBool()},
    {"manual",true},{"guessed",false}});
  }
  sortRows();
  detect();
 }
};
int main(int argc,char**argv){if(argc > 1 && QByteArray(argv[1]) == "--apply") { qputenv("QT_QPA_PLATFORM", "offscreen"); qputenv("QT_QPA_PLATFORMTHEME", ""); } QGuiApplication app(argc,argv);app.setDesktopFileName("titlebars");Backend backend; if(app.arguments().contains("--apply")) { backend.apply(); QTextStream(stdout) << backend.message() << Qt::endl; return backend.message().startsWith(QStringLiteral("Настройки применены")) ? 0 : 1; } QQmlApplicationEngine engine;engine.rootContext()->setContextProperty("backend",&backend);engine.load(QUrl("qrc:/Main.qml"));if(engine.rootObjects().isEmpty())return 1;return app.exec();}
#include "main.moc"
