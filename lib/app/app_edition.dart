import 'app_version.dart';

/// 编译期版本。默认是希比；`flutter build --dart-define=HIBI_EDITION=tsing` 打青合作社定制版。
const String kEditionId = String.fromEnvironment('HIBI_EDITION', defaultValue: '');

const bool kIsTsingEdition = kEditionId == 'tsing';

/// 窗口与安装名。中文界面用全称，其余用产品名。
String editionTitle({required bool chinese}) {
  if (kIsTsingEdition) return chinese ? '青合作社-项目管理' : 'TSING-PM';
  return chinese ? '希比-2023' : 'hibi-2023';
}

/// 关于页和设置里看到的版本。定制版在号后面标明，不另起一套功能版本。
String get kEditionVersionLabel =>
    kIsTsingEdition ? '$kAppDisplayVersion TSING 定制版' : kAppDisplayVersion;
