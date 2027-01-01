// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get settingsHaveChangedReopenAndTryAgain => '設定が変更されました。開き直してお試しください';

  @override
  String get couldntSaveSettingsTryAgain => '設定を保存できませんでした。元の設定で再試行できます';

  @override
  String get thisCanBeSplitIntoThreeSteps =>
      '資料の準備、下書き、送付の3ステップに分けられます。エージェントモードに切り替えると、タスクを作成できます。';

  @override
  String get theTaskOrItsCardHasChanged => 'タスクまたはカードが変更されました';

  @override
  String get thisChatIsClosedItsTaskCan => 'チャットが閉じられたため、タスクの操作を取り消せません';

  @override
  String get theTaskOrItsCardNoLonger => 'タスクまたはカードが見つかりません';

  @override
  String get theCardNowLinksToADifferent => 'カードのリンク先が変更されたため、取り消せません';

  @override
  String get relatedRecordsHaveChangedAndCannotBe => '関連する記録が変更されたため、復元できません';

  @override
  String get currentModel => '現在のモデル';

  @override
  String switchedTo(Object v0, Object v1, Object v2) {
    return '$v0（$v1）。$v2に切り替えました。';
  }

  @override
  String get couldntOpenTheLocalWorkspaceYourData =>
      'ローカルワークスペースを開けませんでした。データは保持されています。もう一度お試しください。';

  @override
  String get reopen => '開き直す';

  @override
  String get movement => '楽章';

  @override
  String get mountain => '山岳';

  @override
  String get note => '音符';

  @override
  String get overture => '前奏曲';

  @override
  String get sonata => 'ソナタ';

  @override
  String get symphony => '交響曲';

  @override
  String get valley => '谷';

  @override
  String get ridge => '尾根';

  @override
  String get summit => '山頂';

  @override
  String get zenith => '天頂';

  @override
  String get year => '年';

  @override
  String get month => '月';

  @override
  String get free => '無料版';

  @override
  String get loading => '読み込み中';

  @override
  String get kFlagshipModel => 'K3 フラッグシップモデル';

  @override
  String get mContextWindow => '100万トークンのコンテキスト';

  @override
  String get highspeed => 'HighSpeed 高速モデル';

  @override
  String get videoInput => '動画入力';

  @override
  String get mQuota => '100万トークンの利用枠が2倍';

  @override
  String get highSpeedQuota => '高速モデルの利用枠が3倍';

  @override
  String get vMWithVision => 'V4.1 1M は画像入力に対応';

  @override
  String get deepReasoning => '高度な推論';

  @override
  String get makeTaskRecurring => '繰り返しを設定';

  @override
  String get startingWithThisOccurrence => '今回から';

  @override
  String get editRecurringTask => '繰り返しタスクを編集';

  @override
  String get deleteRecurringTask => '繰り返しタスクを削除';

  @override
  String get thisOccurrence => 'このタスクのみ';

  @override
  String get thisAndFutureOccurrences => 'このタスク以降';

  @override
  String get changesToTheRecurrenceRuleOrTime =>
      '繰り返しルールとタイムゾーンの変更は、今回以降のタスクに適用してください。';

  @override
  String get checkTheDueDateAndSeriesStatus =>
      '今回以降のタスクを処理できません。期限と繰り返しの状態を確認してください。件数が上限を超えている場合もあります。';

  @override
  String get modelDownloadFailedCheckYourConnectionAnd =>
      'モデルをダウンロードできませんでした。接続を確認して再試行してください。';

  @override
  String get modelDownloadFailedTryAgainLater =>
      'モデルをダウンロードできませんでした。しばらくしてからお試しください。';

  @override
  String get installationCanceledYouCanRetry => 'インストールをキャンセルしました。再試行できます';

  @override
  String get installationDidNotFinishTryAgain => 'インストールが完了しませんでした。もう一度お試しください';

  @override
  String get patchDownloadCanceledYouCanDownloadIt =>
      'パッチのダウンロードをキャンセルしました。再度ダウンロードできます';

  @override
  String get patchVerificationFailedCheckForUpdatesAgain =>
      'パッチの検証に失敗しました。アップデートを再確認してください';

  @override
  String get finishTheCurrentConversationOrInputBefore =>
      'チャットや入力を終えてから再起動してください';

  @override
  String get patchReadyReturnHereToRestart => 'パッチの準備ができました。この画面で再起動してください';

  @override
  String get downloadPausedResumeToContinue => 'ダウンロードを一時停止しました。次回は続きから再開します';

  @override
  String get connectionInterruptedTryAgain => '接続が切れました。もう一度お試しください';

  @override
  String get updateInformationIsUnavailableTryAgainLater =>
      'アップデート情報を取得できません。しばらくしてからお試しください';

  @override
  String get thisUpdateDoesNotSupportYourDevice => 'このアップデートはお使いのデバイスに対応していません';

  @override
  String get theUpdateSignatureDoesNotMatchThe => 'アップデートの署名がアプリと一致しません';

  @override
  String get verificationFailedDownloadTheUpdateAgain =>
      'アップデートを検証できませんでした。再度ダウンロードしてください';

  @override
  String get storageIsFullOrUnavailableFreeUp => '保存できません。空き容量を確認して再試行してください';

  @override
  String get theDownloadServerIsUnavailableTryAgain =>
      'ダウンロードを再開できません。しばらくしてからお試しください';

  @override
  String get allowToworkToInstallAppsThenTap =>
      'ToWorkにインストールを許可してから、インストールして開き直してください';

  @override
  String get thePackageOrVersionDoesNotMatch =>
      'バージョンまたはパッケージ名が一致しません。アップデートを再確認してください';

  @override
  String get anUpdateIsInProgressTryAgain => 'アップデート中です。しばらくしてからお試しください';

  @override
  String get updateIncompleteTryAgain => 'アップデートが完了しませんでした。もう一度お試しください';

  @override
  String get noneLabel => 'なし';

  @override
  String get reminder => 'リマインダー';

  @override
  String get atTheDueTime => '指定時刻';

  @override
  String daysBefore(int v0) {
    return '$v0日前';
  }

  @override
  String hoursBefore(int v0) {
    return '$v0時間前';
  }

  @override
  String minutesBefore(int v0) {
    return '$v0分前';
  }

  @override
  String get add => '追加';

  @override
  String get edit => '編集';

  @override
  String get complete => '完了';

  @override
  String get deleteLabel => '削除';

  @override
  String get change => '変更';

  @override
  String get notSet => '未入力';

  @override
  String get cleared => '消去済み';

  @override
  String get yes => 'はい';

  @override
  String get no => 'いいえ';

  @override
  String record(Object v0) {
    return '記録 $v0';
  }

  @override
  String get someFieldsAreUncertainCheckThemAgainst =>
      '画像から読み取れなかった項目があります。元の画像と照合してください。';

  @override
  String get title => 'タイトル';

  @override
  String get notes => 'メモ';

  @override
  String get status => '状態';

  @override
  String get priority => '優先度';

  @override
  String get due => '期限';

  @override
  String get category => 'カテゴリ';

  @override
  String get steps => 'ステップ';

  @override
  String get tags => 'タグ';

  @override
  String get completedAt => '完了日時';

  @override
  String get recurrence => '繰り返しルール';

  @override
  String get recurrenceTimeZone => '繰り返しのタイムゾーン';

  @override
  String get unavailableCategory => '利用できないカテゴリ';

  @override
  String get completed => '完了済み';

  @override
  String get task => 'タスク';

  @override
  String get inProgress => '進行中';

  @override
  String get high => '高';

  @override
  String get medium => '中';

  @override
  String get low => '低';

  @override
  String get urgent => '緊急';

  @override
  String get canceled => 'キャンセル済み';

  @override
  String taskChanges(Object v0) {
    return 'タスクの変更 $v0件';
  }

  @override
  String get onlyTheSelectedOccurrenceWillChangeOther =>
      '今回のみ変更します。他の日付には元のルールが適用されます。';

  @override
  String get stopsFutureOccurrencesInThisRangeAnd =>
      'この範囲の繰り返しを停止します。完了済みの記録は保持されます。まとめて承認または却下してください。';

  @override
  String get acceptOrRejectTheSeriesChangesTogether =>
      '繰り返しの変更はまとめて承認または却下してください。今後のタスクは順次作成されます。';

  @override
  String get viewAllChanges => '変更をすべて表示';

  @override
  String get seriesTemplate => '繰り返しのテンプレート';

  @override
  String get newLabel => '新規作成';

  @override
  String get update => '更新';

  @override
  String timeZone(Object v0) {
    return 'タイムゾーン $v0';
  }

  @override
  String get keepRepeating => '繰り返しを継続';

  @override
  String get endBoundarySet => '終了条件を設定済み';

  @override
  String get modelApiKeyRequired => 'モデル接続で現在のモデルの API キーを保存してください。';

  @override
  String get modelSettingsChangedSendANewRequest =>
      'モデル設定が変更されました。新しいリクエストを送信してください。完了した操作は保持されます。';

  @override
  String get inputIsTooLongShortenItOr => '入力を短くするか、複数に分けてください。履歴は保持されています。';

  @override
  String get requestStopped => 'リクエストを停止しました。';

  @override
  String get theContextOrActionLimitHasBeen =>
      'コンテキストまたは実行回数の上限です。新しいチャットを開始してください。';

  @override
  String get theChatOrRecordHasChangedFinish =>
      'チャットまたは記録が変更されました。保留中のリクエストを処理するか、チャットを開き直してください。';

  @override
  String get theRecordOrTableStructureHasSince =>
      '記録またはテーブルの構成が変更されたため、上書きできません。';

  @override
  String get couldntCompleteTheActionYourDataIs =>
      '操作を完了できませんでした。元のデータは保持されています。もう一度お試しください。';

  @override
  String get checkYourModelCredentialsAndAccessIn =>
      'モデルにアクセスできません。モデル接続設定を確認してください。';

  @override
  String get modelRateLimitReachedTryAgainLater =>
      'モデルのリクエスト上限に達しました。しばらくしてからお試しください。';

  @override
  String get thisAccountIsOutOfQuotaSelect =>
      'このアカウントの利用枠を使い切りました。モデルを切り替えて再試行してください。';

  @override
  String get theSourceImageIsUnavailableSelectIt =>
      '元の画像を利用できません。スクリーンショットの読み込み画面で選び直してください。';

  @override
  String get couldntReadTheSourceImageTryAgain =>
      '元の画像を読み込めません。しばらくしてからお試しください。';

  @override
  String get modelSettingsChangedDuringTheRequestRetry =>
      '処理中にモデル設定が変更されました。現在のモデルで再試行できます。';

  @override
  String get modelProviderUnavailable =>
      'モデルサービスが処理を完了できませんでした。しばらくしてから再試行するか、モデルを切り替えてください。';

  @override
  String get modelOutputLimitReached =>
      'モデルの出力が上限に達しました。完了済みの変更は保存されています。再試行するか、モデルを切り替えてください。';

  @override
  String get inputOrToolResultsAreTooLong =>
      '入力またはツールの結果が長すぎます。リクエストを分けてください。完了した操作は保持されます。';

  @override
  String get actionLimitReachedSendAnotherRequestOr =>
      '実行回数の上限です。新しいリクエストを送るか、新しいチャットを開始してください。';

  @override
  String get theTargetHasChangedYouCanReplan => '対象が変更されました。計画を立て直せます。';

  @override
  String get connectionInterruptedOrModelTimedOutTry =>
      '接続が切れたか、モデルがタイムアウトしました。再試行できます。';

  @override
  String get theModelResponseFailedValidationThisBatch =>
      'モデルの応答を検証できなかったため、変更を適用しませんでした。';

  @override
  String get requestIncompleteYouCanRetryCompletedActions =>
      'リクエストを完了できませんでした。完了した操作は保持されます。再試行できます。';

  @override
  String get changesUndone => '変更を取り消しました';

  @override
  String awaitingConfirmation(Object v0) {
    return '確認待ち $v0件';
  }

  @override
  String get requestSavedReadyToContinue => 'リクエストを保存しました。再開を待っています';

  @override
  String get working => '処理中';

  @override
  String get replySaved => '返信を保存しました';

  @override
  String actionBatchesSubmitted(Object v0) {
    return '$v0件の操作グループを送信しました';
  }

  @override
  String get requestStoppedBuild => 'リクエストを停止しました';

  @override
  String completedActionBatchesRetained(Object v0) {
    return '完了した$v0件の操作グループは保持されます。';
  }

  @override
  String earlierTurnsOutsideThisRequestFullHistory(Object v0) {
    return '以前の$v0往復は今回の送信対象外です。履歴はすべて確認できます。';
  }

  @override
  String earlierTurnsOutsideThisRequestFullHistoryIsAvailable(Object v0) {
    return '以前の$v0往復は今回の送信対象外です。過去の内容については詳細を補足してください。';
  }

  @override
  String get actions => '操作';

  @override
  String selectLabel(Object v0) {
    return '$v0を選択';
  }

  @override
  String approvalFieldValue(String label, String value) {
    return '$label：$value';
  }

  @override
  String fieldWithUnit(String label, String unit) {
    return '$label（$unit）';
  }

  @override
  String confirmSelection(int count) {
    return '$count件を確定';
  }

  @override
  String rejectAllPending(Object count) {
    return '全$count件を却下';
  }

  @override
  String get rejectAction => '却下';

  @override
  String get acceptAll => 'すべて承認';

  @override
  String acceptSelected(Object v0) {
    return '選択項目を承認（$v0）';
  }

  @override
  String rejectSelected(Object v0) {
    return '$v0件を却下';
  }

  @override
  String get refreshChanges => '差分を更新';

  @override
  String get continueWithCurrentModel => '現在のモデルで続ける';

  @override
  String get continueWithAutoModel => '自動選択で続ける';

  @override
  String get continueLabel => '処理を続ける';

  @override
  String get cancelRequest => '今回の操作をキャンセル';

  @override
  String get retry => '再試行';

  @override
  String get undoThisBatch => 'このグループの変更を取り消す';

  @override
  String get undoAllChangesInThisRequest => '今回の変更をすべて取り消す';

  @override
  String get undo => '取り消す';

  @override
  String name(Object v0, Object v1) {
    return '名前　$v0 → $v1';
  }

  @override
  String description(Object v0, Object v1) {
    return '説明　$v0$v1';
  }

  @override
  String get addField => 'フィールドを追加';

  @override
  String editField(Object v0, Object v1) {
    return 'フィールドを変更　$v0 → $v1';
  }

  @override
  String removeField(Object v0) {
    return 'フィールドを削除　$v0';
  }

  @override
  String get field => 'フィールド';

  @override
  String get type => '種類';

  @override
  String get requirement => '条件';

  @override
  String get required => '必須';

  @override
  String get optional => '任意';

  @override
  String get createTable => 'テーブルを作成';

  @override
  String get editTable => 'テーブルを編集';

  @override
  String get noChangesToTheTable => '現在のテーブルと同じ内容です';

  @override
  String get number => '数値';

  @override
  String currencyDecimalPlaces(Object v0) {
    return '金額（小数点以下$v0桁）';
  }

  @override
  String get date => '日付';

  @override
  String get dateAndTime => '日時';

  @override
  String get singleSelect => '単一選択';

  @override
  String get yesNo => 'はい／いいえ';

  @override
  String get text => 'テキスト';

  @override
  String get glm => '智譜 GLM';

  @override
  String get otherOpenaiCompatible => 'その他（OpenAI形式）';

  @override
  String get enterAValidKeyWithoutSpacesOr => '有効なキーを入力してください。空白と改行は使用できません';

  @override
  String get secureStorageIsUnavailableUnlockTheDevice =>
      '安全なストレージを利用できません。デバイスのロックを解除して再試行してください';

  @override
  String get modelAccountsChanged =>
      'アカウント情報が変わったため、操作は反映されませんでした。もう一度選択してください。';

  @override
  String get settingsChangedReloadAndTryAgain => '設定が変更されました。再読み込みしてください';

  @override
  String get enterAKeyForTheSelectedProvider => '選択したプロバイダと地域のキーを入力してください';

  @override
  String get couldntReadOrSaveLocalSettingsTry => '設定を読み書きできません。もう一度お試しください';

  @override
  String get enterAValidModelNameAndKey => '有効なモデル名とキーを入力してください';

  @override
  String get authenticationFailedCheckTheKeyApiProduct =>
      '認証できませんでした。キー、API製品、モデルの利用権限を確認してください（401）';

  @override
  String get accessDeniedCheckYourSubscriptionAndApi =>
      'アクセスが拒否されました。プランまたはAPIの利用範囲を確認してください（403）';

  @override
  String get rateLimitReachedTryAgainLater =>
      'リクエスト上限に達しました。しばらくしてからお試しください（429）';

  @override
  String get quotaOrBalanceExhaustedCheckTheProvider =>
      '利用枠または残高を使い切りました。プロバイダの管理画面を確認してください';

  @override
  String get modelOrEndpointNotFoundCheckYour =>
      'モデルまたはAPIが見つかりません。モデルIDと接続先を確認してください。';

  @override
  String get testCanceled => 'テストをキャンセルしました';

  @override
  String get connectionTimedOutCheckYourNetworkAnd =>
      '接続がタイムアウトしました。接続を確認して再試行してください';

  @override
  String get connectionFailedTryAgain => '接続できませんでした。もう一度お試しください';

  @override
  String get theServiceReturnedAnIncompleteResponseTry =>
      '応答を読み取れませんでした。しばらくしてからお試しください';

  @override
  String get couldntCompleteTheActionTryAgain => '操作を完了できませんでした。もう一度お試しください';

  @override
  String get fast => '高速';

  @override
  String get viewSourceChat => '元のチャットを表示';

  @override
  String get viewTaskSourceChat => 'タスクの元のチャットを表示';

  @override
  String quotaResetsIn(Object v0) {
    return '$v0後にリセット';
  }

  @override
  String modelPauseStatus(Object v0, Object v1) {
    return '$v0。$v1';
  }

  @override
  String cooldownEndsIn(Object v0) {
    return '$v0後に一時停止を解除';
  }

  @override
  String get cooldownEndsSoon => 'まもなく一時停止を解除';

  @override
  String get quotaPeriodEnded => '集計期間が終了しました。利用枠を更新してください。';

  @override
  String get resetsSoon => 'まもなくリセット';

  @override
  String get noKey => 'キー未入力';

  @override
  String get unavailable => '利用できません';

  @override
  String get restore => '復元';

  @override
  String left(Object v0, Object v1) {
    return '$v0 残り$v1%';
  }

  @override
  String balance(Object v0) {
    return '残高 $v0';
  }

  @override
  String quotaUsed(Object v0, Object v1, Object v2) {
    return '$v0の利用率 $v1%$v2';
  }

  @override
  String used(Object v0) {
    return '$v0%使用済み';
  }

  @override
  String get checkQuotaInTheProviderConsole => '利用枠はプロバイダの管理画面で確認できます';

  @override
  String get quotaNotCheckedYet => '利用枠は未取得です';

  @override
  String get accountBalance => 'アカウント残高';

  @override
  String get daily => '日次';

  @override
  String get weekly => '週次';

  @override
  String get monthly => '月次';

  @override
  String remaining(Object v0, Object v1) {
    return '$v0、残り$v1';
  }

  @override
  String get upwardTrend => '上昇グラフ';

  @override
  String get archiveBox => 'アーカイブボックス';

  @override
  String get home => '家';

  @override
  String get briefcase => 'ブリーフケース';

  @override
  String get heart => 'ハート';

  @override
  String get openBook => '開いた本';

  @override
  String get wallet => '財布';

  @override
  String get shoppingCart => 'カート';

  @override
  String get cutlery => 'カトラリー';

  @override
  String get plane => '飛行機';

  @override
  String get dumbbell => 'ダンベル';

  @override
  String get graduationCap => '卒業帽';

  @override
  String get camera => 'カメラ';

  @override
  String get gift => 'ギフト';

  @override
  String get car => '車';

  @override
  String get pawPrint => '足跡';

  @override
  String get leaf => '葉';

  @override
  String get star => '星';

  @override
  String get flag => '旗';

  @override
  String get code => 'コード';

  @override
  String get pen => 'ペン';

  @override
  String get person => '人物';

  @override
  String get folder => 'フォルダ';

  @override
  String get mistBlue => 'ミストブルー';

  @override
  String get stone => 'グレージュ';

  @override
  String get sage => 'セージグリーン';

  @override
  String get wheat => '小麦色';

  @override
  String get terracotta => 'テラコッタ';

  @override
  String get lavenderGray => 'グレイッシュパープル';

  @override
  String get slate => 'ブルーグレー';

  @override
  String get warmGray => 'ウォームグレー';

  @override
  String get newSubcategory => 'サブカテゴリを作成';

  @override
  String get rename => '名前を変更';

  @override
  String get reorder => '並べ替え';

  @override
  String get moveUp => '上へ';

  @override
  String get moveDown => '下へ';

  @override
  String get archive => 'アーカイブ';

  @override
  String get restoreCategory => 'カテゴリを復元';

  @override
  String get deletePermanently => '完全に削除';

  @override
  String tasks(num v0) {
    return 'タスク$v0件';
  }

  @override
  String subcategories(num v0) {
    return 'サブカテゴリ$v0件';
  }

  @override
  String recurringSeries(num v0) {
    return '繰り返し$v0件';
  }

  @override
  String deleteLabelBuild(Object v0) {
    return '「$v0」を削除しますか？';
  }

  @override
  String contains(Object v0) {
    return '$v0が含まれています。';
  }

  @override
  String get moveTasksToUncategorizedAndPromoteSubcategories =>
      'タスクを「未分類」に移し、サブカテゴリを最上位に移す';

  @override
  String get deleteTasksAndSubcategories => 'タスクとサブカテゴリも削除';

  @override
  String get futureTasksInThisCategoryWillMove =>
      '今後の繰り返しタスクも「未分類」に移します。サブカテゴリ内の繰り返しは元のカテゴリに残ります。';

  @override
  String alsoStopTheseSeries(Object v0) {
    return '繰り返し$v0件も停止します。';
  }

  @override
  String keepTheTasksMovedElsewhereOrUncategorized(Object v0) {
    return 'すでに他のカテゴリや未分類に移したタスク$v0件は保持し、繰り返しを解除します。';
  }

  @override
  String get cancel => 'キャンセル';

  @override
  String get icon => 'アイコン';

  @override
  String get color => '色';

  @override
  String get done => '完了';

  @override
  String get deleteCategory => 'このカテゴリを削除';

  @override
  String get editCategory => 'カテゴリを編集';

  @override
  String get newCategory => 'カテゴリを作成';

  @override
  String get close => '閉じる';

  @override
  String get categoryName => 'カテゴリ名';

  @override
  String iconIcongrid(Object v0) {
    return 'アイコン、$v0';
  }

  @override
  String get selected => '選択済み';

  @override
  String get notSelected => '未選択';

  @override
  String colorItemOf(Object v0, Object v1, Object v2, Object v3) {
    return '色、$v0、$v1、$v2件中$v3番目';
  }

  @override
  String get topLevel => '最上位カテゴリ';

  @override
  String parent(Object v0) {
    return '親カテゴリ、$v0';
  }

  @override
  String get parentParentrow => '親カテゴリ';

  @override
  String get aCategoryWithSubcategoriesMustStayAt =>
      'サブカテゴリを含むカテゴリは、別のカテゴリの下に移せません';

  @override
  String moveUnder(Object v0) {
    return '$v0に移動';
  }

  @override
  String get archiveCategory => 'このカテゴリをアーカイブ';

  @override
  String get hidesThisCategoryWhenCreatingTasksIts =>
      'データは保持され、新規タスクのカテゴリ候補から外れます';

  @override
  String get notificationsAndReminders => '通知とリマインダー';

  @override
  String get couldntOpenNotificationSettingsTryAgain =>
      '通知設定を開けませんでした。もう一度お試しください。';

  @override
  String get localWorkspaceIsntReady => 'ワークスペースの準備中です。';

  @override
  String get checkingPermissions => 'システムの権限を確認中…';

  @override
  String get localNotificationsAreUnavailableOnThisPlatform =>
      'このプラットフォームはローカル通知に対応していません';

  @override
  String get systemNotificationsEnabled => '通知はオンです';

  @override
  String get notificationsAreOffYourReminderRulesAre =>
      '通知はオフです。リマインダーの設定は保持されています。';

  @override
  String get backgroundMaintenanceRegisteredTheSystemControlsTiming =>
      'バックグラウンド処理を登録しました。実行時刻はシステムが決定します。';

  @override
  String get backgroundRegistrationFailedRemindersCanStillBe =>
      'バックグラウンド処理を登録できませんでした。アプリの使用中は通知を予約できます。';

  @override
  String get foregroundMaintenanceOnlyDigestGenerationPausesWhen =>
      'アプリの使用中に更新します。終了中はダイジェストの生成が一時停止します。';

  @override
  String get retryBackgroundMaintenance => 'バックグラウンド処理を再登録';

  @override
  String scheduledPending(Object v0, Object v1) {
    return '登録済み$v0件、予約待ち$v1件。実際の配信はシステムが管理します。';
  }

  @override
  String get dueRemindersMayArriveLateEnableExact =>
      '期限通知が遅れる場合があります。時間どおりに受け取るには正確なアラームを許可してください。';

  @override
  String get someRemindersWerentScheduledTryAgain =>
      '一部の通知を予約できませんでした。再試行してください。';

  @override
  String get checkAndRetry => '確認して再試行';

  @override
  String get enableNotifications => '通知をオンにする';

  @override
  String get enableExactAlarms => '正確なアラームを許可';

  @override
  String get systemNotificationSettings => 'システムの通知設定';

  @override
  String get scheduleDetails => '予約の詳細';

  @override
  String get setAReminderOnTheTaskUp =>
      'リマインダーを設定したタスクが対象です。今後30日間で最大60件、日次ダイジェストは最大7日分を予約します。内容は予約時点のデータです。';

  @override
  String get schedulingResumesInTheBackgroundOrWhen =>
      'バックグラウンドまたは次回起動時に予約を追加します。省電力設定、集中モード、強制終了により通知が届かない場合があります。';

  @override
  String get created => '作成済み';

  @override
  String get today => '今日';

  @override
  String get tomorrow => '明日';

  @override
  String get nextMonday => '次の月曜日';

  @override
  String formattedValue(Object v0, Object v1) {
    return '$v0月$v1日';
  }

  @override
  String get noDueDate => '期限なし';

  @override
  String get whenDue => '期限時刻';

  @override
  String get minutesBeforeBuild => '15分前';

  @override
  String get hourBefore => '1時間前';

  @override
  String get dayBefore => '1日前';

  @override
  String get newTask => 'タスクを作成';

  @override
  String get taskTitle => 'タスク名';

  @override
  String get create => '作成';

  @override
  String get addANote => 'メモを追加';

  @override
  String get dueDate => '期限日';

  @override
  String get setTime => '時刻を設定';

  @override
  String get chooseDate => '日付を選択';

  @override
  String get ok => '確定';

  @override
  String get uncategorized => '未分類';

  @override
  String get backToToday => '今日に戻る';

  @override
  String get restored => '復元しました';

  @override
  String get deleted => '削除しました';

  @override
  String filterCategory(Object v0) {
    return 'カテゴリで絞り込み：$v0';
  }

  @override
  String chooseDateBuild(Object v0) {
    return '$v0、日付を選択';
  }

  @override
  String get collapseDailyOverview => '今日の概要を閉じる';

  @override
  String get mtwtfss => '月火水木金土日';

  @override
  String formattedValueBuild(Object v0, Object v1, Object v2, Object v3) {
    return '$v0年$v1月$v2日（$v3）';
  }

  @override
  String get thatDay => '当日';

  @override
  String pending(Object v0, Object v1) {
    return '$v0の未完了タスク $v1件';
  }

  @override
  String overdue(Object v0) {
    return '期限超過 $v0件';
  }

  @override
  String completion(Object v0) {
    return '$v0の進捗';
  }

  @override
  String get allLabel => 'すべて';

  @override
  String get overdueBuild => '期限超過';

  @override
  String get noTasks => 'タスクはありません';

  @override
  String completedBuild(Object v0) {
    return '完了 $v0件';
  }

  @override
  String get allTasks => 'すべてのタスク';

  @override
  String get setADueDateBeforeEnablingRecurrence => '繰り返しを設定する前に今回の期限を指定してください';

  @override
  String get selectedOccurrencesDeleted => '選択範囲を削除しました';

  @override
  String get recurringTaskUpdated => '繰り返しタスクを更新しました';

  @override
  String get undone => '取り消しました';

  @override
  String get dateIsOutsideAvailableTimeZoneData =>
      'タイムゾーンデータの範囲外です。終了日を早めてください';

  @override
  String get updatesRecurrenceForTheSelectedRangeEarlier =>
      '選択範囲の繰り返し予定を更新します。それ以前の記録と完了済みタスクは保持されます。';

  @override
  String get changesOnlyThisOccurrenceOtherDatesAnd => '他の日付と繰り返し設定は変わりません。';

  @override
  String changesAddedEditedDeleted(Object v0, Object v1, Object v2) {
    return '変更内容：追加$v0件、変更$v1件、削除$v2件';
  }

  @override
  String get collapseRecords => '履歴を閉じる';

  @override
  String viewAllRecords(Object v0) {
    return '全$v0件の履歴を表示';
  }

  @override
  String get confirmDeletion => '削除を確定';

  @override
  String get confirmChanges => '変更を確定';

  @override
  String previously(Object v0) {
    return '変更前：$v0';
  }

  @override
  String get repeat => '繰り返し';

  @override
  String get timeZoneBuild => 'タイムゾーン';

  @override
  String get setADueTimeToPreviewUpcoming => '期限を設定すると次回以降の日付を確認できます';

  @override
  String thisOccurrenceBuild(Object v0) {
    return '今回：$v0';
  }

  @override
  String get noUpcomingDatesTheEndConditionHas => '次回の予定はありません（終了条件に到達）';

  @override
  String get upcomingDates => '次回以降の予定';

  @override
  String timeZoneDataIsAvailableThroughShorten(Object v0) {
    return 'このタイムゾーンのデータは$v0年までです。表示範囲を短くしてください';
  }

  @override
  String get previewUnavailableForThisRuleOrTime =>
      'このルールまたはタイムゾーンはプレビューに対応していません';

  @override
  String get dateRangeIsTooLargeShortenThe => '繰り返し間隔または日付範囲を短くしてください';

  @override
  String get enterATitleBeforeClosing => '閉じる前にタイトルを入力してください';

  @override
  String get taskUnavailable => 'タスクが見つかりません';

  @override
  String get itMayHaveBeenDeletedOrChanged => '削除されたか、別の端末で変更された可能性があります';

  @override
  String get backToTasks => 'タスク一覧に戻る';

  @override
  String get more => 'その他';

  @override
  String markIncomplete(Object v0) {
    return '未完了に戻す、$v0';
  }

  @override
  String markComplete(Object v0) {
    return '完了にする、$v0';
  }

  @override
  String get addANoteBuildtitlearea => 'メモを追加…';

  @override
  String get originalCategoryArchived => '元のカテゴリはアーカイブ済みです';

  @override
  String get dueBuildfields => '期限';

  @override
  String get overdueBuildfields => '期限を過ぎています';

  @override
  String get addTag => 'タグを追加';

  @override
  String get fromChat => 'チャットから作成';

  @override
  String get originalChatDeleted => '元のチャットは削除されました';

  @override
  String get originalChatUnavailable => '元のチャットを開けません';

  @override
  String createdFromChatDoubleTapToView(Object v0) {
    return 'チャットから作成。原文：$v0。ダブルタップでチャットを表示';
  }

  @override
  String createdBuildmeta(Object v0) {
    return '作成日時 $v0';
  }

  @override
  String updated(Object v0) {
    return '更新日時 $v0';
  }

  @override
  String completedBuildmeta(Object v0) {
    return '完了日時 $v0';
  }

  @override
  String get deleteThisTask => 'このタスクを削除';

  @override
  String get copyTitle => 'タイトルをコピー';

  @override
  String get titleCopied => 'タイトルをコピーしました';

  @override
  String get deleteThisTaskConfirmdelete => 'このタスクを削除しますか？';

  @override
  String willBeDeletedYouCanUndoWithin(Object v0) {
    return '「$v0」を削除します。10秒以内なら取り消せます。';
  }

  @override
  String get chooseDateBuild2 => '日付を選択…';

  @override
  String get time => '時刻';

  @override
  String get addTime => '時刻を追加';

  @override
  String get resetDueTime => '18:00 に戻す';

  @override
  String get clearRelativeReminderHint =>
      '期限を解除すると期限に連動する通知は削除されます。日時を指定した通知は残ります。';

  @override
  String get clearDueDate => '期限を解除';

  @override
  String get removesTheTaskFromTodayThisWeek =>
      '解除すると「今日」「今週」「期限超過」の絞り込み対象から外れます';

  @override
  String get decrease => '減らす';

  @override
  String get increase => '増やす';

  @override
  String doubleTapToEdit(Object v0, Object v1) {
    return '$v0、$v1。ダブルタップで変更';
  }

  @override
  String selectTask(Object v0) {
    return 'タスクを選択：$v0';
  }

  @override
  String restoreTask(Object v0) {
    return 'タスクを未完了に戻す：$v0';
  }

  @override
  String completeTask(Object v0) {
    return 'タスクを完了：$v0';
  }

  @override
  String get rescheduleTask => '期限を変更';

  @override
  String get deleteTask => 'タスクを削除';

  @override
  String get restoreTaskCustomactions => 'タスクを未完了に戻す';

  @override
  String get completeTaskConfirmremainingsteps => 'タスクを完了';

  @override
  String get addReminder => 'リマインダーを追加';

  @override
  String deleteReminder(Object v0) {
    return 'リマインダーを削除：$v0';
  }

  @override
  String get upToReminders => 'リマインダーは5件まで';

  @override
  String get recurringTasksSendRemindersBeforeEachDue =>
      '繰り返しタスクは毎回、期限の前に通知します';

  @override
  String get minutes => '分';

  @override
  String get hours => '時間';

  @override
  String get days => '日';

  @override
  String get minutesBeforeBuild2 => '5分前';

  @override
  String get minutesBeforeBuild3 => '15分前';

  @override
  String get minutesBeforeBuild4 => '30分前';

  @override
  String get hourBeforeBuild => '1時間前';

  @override
  String get dayBeforeBuild => '1日前';

  @override
  String get relativeToDueTime => '期限から指定';

  @override
  String get setADueTimeFirst => '先に期限を設定してください';

  @override
  String get custom => 'カスタム';

  @override
  String get reminderLeadTime => '通知のタイミング';

  @override
  String get addBuild => '追加';

  @override
  String get specificTime => '日時を指定';

  @override
  String get am => '午前9:00';

  @override
  String get pm => '正午';

  @override
  String get pmBuild => '18:00';

  @override
  String get pmBuild2 => '20:00';

  @override
  String get customRuleReadOnly => 'カスタムルール（編集不可）';

  @override
  String get resetRule => 'ルールをリセット';

  @override
  String get week => '週';

  @override
  String get frequency => '頻度';

  @override
  String get dailyBuild => '毎日';

  @override
  String get weeklyBuild => '毎週';

  @override
  String get monthlyBuild => '毎月';

  @override
  String get yearly => '毎年';

  @override
  String get interval => '間隔';

  @override
  String get every => '毎';

  @override
  String get repeatInterval => '繰り返し間隔';

  @override
  String get repeatOn => '曜日';

  @override
  String get monthlyDayPrefix => '毎月';

  @override
  String get monthlyDaySuffix => '日';

  @override
  String get dayOfMonth => '毎月の日付';

  @override
  String get day => '日';

  @override
  String get ends => '終了';

  @override
  String get never => 'なし';

  @override
  String get onDate => '日付で指定';

  @override
  String get afterNOccurrences => '回数で指定';

  @override
  String get numberOfOccurrences => '繰り返し回数';

  @override
  String get times => '回';

  @override
  String get fixedTimeZone => '固定タイムゾーン';

  @override
  String get shortMonthsUseTheLastDayDuring =>
      '指定日がない月は月末を使用します。夏時間で存在しない時刻は次の有効な時刻に移し、重複する時刻は1回だけ実行します。';

  @override
  String summary(Object v0) {
    return '概要：$v0';
  }

  @override
  String get saveRecurrence => '繰り返し設定を保存';

  @override
  String get clearRecurrence => '解除しますか？';

  @override
  String get clearRecurrenceBuild => '繰り返しを解除';

  @override
  String unfinishedSteps(Object v0) {
    return '未完了のステップが$v0件あります';
  }

  @override
  String get back => '戻る';

  @override
  String get taskCompleted => 'タスクを完了しました';

  @override
  String get taskReopened => 'タスクを未完了に戻しました';

  @override
  String get stepDeleted => 'ステップを削除しました';

  @override
  String get progressUpdated => '進捗を更新しました';

  @override
  String get enterAStepName => 'ステップ名を入力してください';

  @override
  String get stepsHaveChangedReviewThemBeforeSaving =>
      'ステップが変更されました。内容を確認してから保存してください';

  @override
  String get stepName => 'ステップ名';

  @override
  String get discardEditsTitle => '編集中の内容を破棄しますか？';

  @override
  String get discardEditsNote => '閉じると保存していない変更は失われます。';

  @override
  String get continueEditing => '編集を続ける';

  @override
  String get discardEdits => '編集を破棄';

  @override
  String get saveStep => 'ステップを保存';

  @override
  String get addStep => 'ステップを追加';

  @override
  String get doneOrganizing => '整理を終了';

  @override
  String get organize => '整理';

  @override
  String moveStepUp(Object v0) {
    return 'ステップ$v0を上へ';
  }

  @override
  String moveStepDown(Object v0) {
    return 'ステップ$v0を下へ';
  }

  @override
  String deleteStep(Object v0) {
    return 'ステップ$v0を削除';
  }

  @override
  String get nextStep => '次のステップ';

  @override
  String get nextStepRow => '、次のステップ';

  @override
  String step(Object v0, Object v1, Object v2) {
    return 'ステップ$v0、$v1$v2';
  }

  @override
  String get tagName => 'タグ名';

  @override
  String get thisWeek => '今週';

  @override
  String get pendingLabel => '未処理';

  @override
  String todayDuesmartlabel(Object v0) {
    return '今日$v0';
  }

  @override
  String tomorrowDuesmartlabel(Object v0) {
    return '明日$v0';
  }

  @override
  String yesterday(Object v0) {
    return '昨日$v0';
  }

  @override
  String formattedValueDuesmartlabel(Object v0, Object v1, Object v2) {
    return '$v0月$v1日$v2';
  }

  @override
  String overdueDuebadgelabel(Object v0) {
    return '期限超過 $v0';
  }

  @override
  String daysOverdue(int v0) {
    return '期限を$v0日超過';
  }

  @override
  String hoursOverdue(int v0) {
    return '期限を$v0時間超過';
  }

  @override
  String get justOverdue => '期限を過ぎたばかりです';

  @override
  String daysLeft(int v0) {
    return '残り$v0日';
  }

  @override
  String hoursLeft(int v0) {
    return '残り$v0時間';
  }

  @override
  String minutesLeft(int v0) {
    return '残り$v0分';
  }

  @override
  String todayRelativetimelabel(Object v0) {
    return '今日 $v0';
  }

  @override
  String yesterdayRelativetimelabel(Object v0) {
    return '昨日 $v0';
  }

  @override
  String get later => 'それ以降';

  @override
  String get mon => '月';

  @override
  String get tue => '火';

  @override
  String get wed => '水';

  @override
  String get thu => '木';

  @override
  String get fri => '金';

  @override
  String get sat => '土';

  @override
  String everySummary(Object v0) {
    return '毎$v0';
  }

  @override
  String everySummary2(Object v0, Object v1) {
    return '$v0$v1ごと';
  }

  @override
  String formattedValueSummary(Object v0) {
    return '$v0曜';
  }

  @override
  String daySummary(Object v0) {
    return '$v0日';
  }

  @override
  String get neverEnds => '終了日なし';

  @override
  String occurrences(Object v0) {
    return '全$v0回';
  }

  @override
  String endsSummary(Object v0, Object v1, Object v2) {
    return '$v0年$v1月$v2日まで';
  }

  @override
  String get doesNotRepeat => '繰り返さない';

  @override
  String get customRule => 'カスタムルール';

  @override
  String minBeforeDue(Object v0) {
    return '期限の$v0分前';
  }

  @override
  String hrBeforeDue(Object v0) {
    return '期限の$v0時間前';
  }

  @override
  String hrMinBeforeDue(Object v0, Object v1) {
    return '期限の$v0時間$v1分前';
  }

  @override
  String daysBeforeDue(Object v0) {
    return '期限の$v0日前';
  }

  @override
  String daysHrBeforeDue(Object v0, Object v1) {
    return '期限の$v0日と$v1時間前';
  }

  @override
  String customRemindrulelabel(Object v0, Object v1, Object v2) {
    return '$v0月$v1日 $v2（カスタム）';
  }

  @override
  String get copyCode => 'コードをコピー';

  @override
  String get codeCopied => 'コードをコピーしました';

  @override
  String get avatar => 'プロフィール画像';

  @override
  String get processing => '処理中';

  @override
  String formattedValueBuild2(Object v0, Object v1) {
    return '$v0年$v1月';
  }

  @override
  String get previousWeek => '前の週';

  @override
  String get previousMonth => '前の月';

  @override
  String get nextWeek => '次の週';

  @override
  String get nextMonth => '次の月';

  @override
  String tasksBuild(Object v0) {
    return '、タスク$v0件';
  }

  @override
  String formattedValueBuild3(Object v0, Object v1, Object v2, Object v3) {
    return '$v0年$v1月$v2日$v3';
  }

  @override
  String get dismiss => '通知を閉じる';

  @override
  String get collapseSidebar => 'サイドバーを閉じる';

  @override
  String get copyReply => '返信をコピー';

  @override
  String get copied => 'コピーしました';

  @override
  String get saving => '保存中';

  @override
  String subscriptionTier(Object v0) {
    return 'プラン $v0';
  }

  @override
  String get inDevelopment => '開発中';

  @override
  String get search => '検索';

  @override
  String get clearSearch => '検索をクリア';

  @override
  String get newType => '種類を追加';

  @override
  String items(Object v0) {
    return '、$v0件';
  }

  @override
  String get savingTryAgainShortly => '保存中です。しばらくしてからお試しください';

  @override
  String get recordChangedReopenAndTryAgain => '記録が変更されました。開き直してください';

  @override
  String get actionAlreadySubmittedCheckTheLatestRecord =>
      'すでに送信されています。最新の記録を確認してください';

  @override
  String get invalidContentOrCategoryRelationshipCheckAnd =>
      '内容またはカテゴリの関係が正しくありません。確認して再試行してください';

  @override
  String get recordNoLongerExistsRefreshAndTry => '記録が見つかりません。更新して再試行してください';

  @override
  String get couldntSaveYourDataIsSafeTry =>
      '保存できませんでした。元のデータは保持されています。もう一度お試しください';

  @override
  String get webToolsMonthly => 'ウェブツール（月間）';

  @override
  String get dailyOrder => '日次';

  @override
  String get quota => '利用枠';

  @override
  String get periodQuota => '期間別の利用枠';

  @override
  String get hoursOrder => '5時間';

  @override
  String get tasksAndDailyDigest => 'タスクと日次ダイジェスト';

  @override
  String get yourTaskRemindersAndDailyDigests => '設定したタスクのリマインダーと日次ダイジェスト';

  @override
  String get textFiles => 'テキストファイル';

  @override
  String get chooseAValidTopLevelCategory => '有効な最上位カテゴリを選択してください';

  @override
  String get invalidChatForThisMessage => 'このメッセージのチャットが無効です';

  @override
  String get newChat => '新しいチャット';

  @override
  String get chatNotFound => 'チャットが見つかりません';

  @override
  String get messageIdAlreadyExists => 'メッセージIDはすでに存在します';

  @override
  String get messageIdBelongsToAnotherChat => 'メッセージIDは別のチャットで使用されています';

  @override
  String get messagesCantBeMovedBetweenChats => 'メッセージを別のチャットに移動できません';

  @override
  String get chatName => 'チャット名';

  @override
  String get typeAlreadyExists => 'この種類はすでに存在します';

  @override
  String get tableName => 'テーブル名';

  @override
  String get fieldNotFound => 'フィールドが見つかりません';

  @override
  String get fieldName => 'フィールド名';

  @override
  String get provideAValueForExistingRecordsBefore =>
      '必須フィールドには既存の記録の値も入力してください';

  @override
  String get keepAtLeastOneField => 'フィールドを1つ以上残してください';

  @override
  String get aTableWithThisIdentifierAlreadyExists => '同じ識別子のテーブルがすでにあります';

  @override
  String get invalidOrDuplicateRowId => '行IDが無効か、すでに存在します';

  @override
  String get thisRecordAlreadyExistsAndCantBe => 'この記録はすでに存在するため、上書きして復元できません';

  @override
  String get recordDeleted => 'この記録は削除されました';

  @override
  String get analysisOfHoldingsPng => 'スクリーンショット「持仓_0921.png」の分析';

  @override
  String get nameNewTableSheet => '名前';

  @override
  String get kweichowMoutai => '貴州茅台酒';

  @override
  String get sharesHeld => '保有数（株）';

  @override
  String get currentPrice => '現在値';

  @override
  String get byd => 'BYD';

  @override
  String get newRecord => '新しい記録';

  @override
  String get theseAiChangesHaveBeenProcessedReopen =>
      'このAIの変更は処理済みです。確認待ちの記録を開き直してください';

  @override
  String get theSelectedChangeNoLongerExists => '選択した変更が見つかりません';

  @override
  String get recordDeletedOrMovedToAnotherTable =>
      '記録が削除または移動されました。もう一度確認してください';

  @override
  String get aChangeCannotIncludeTheSameField => '同じフィールドを1回の変更で複数回指定できません';

  @override
  String get incompleteDeletionSnapshotReviewAgain =>
      '削除前の記録が不完全です。もう一度確認してください';

  @override
  String get recordUpdatedReviewTheAiChangesAgain =>
      '記録が更新されました。AIの変更を再確認してください';

  @override
  String get recordChangedSinceThisAiUpdateUndo =>
      '記録がその後変更されたため、AIの変更を取り消せません';

  @override
  String get tableMissingOrArchived => 'テーブルが見つからないか、アーカイブされています';

  @override
  String get dataTypeNoLongerExistsChooseAgain => 'データの種類が見つかりません。選び直してください';

  @override
  String get invalidOrDuplicateDataTypeName => '種類名が無効か、重複しています';

  @override
  String get tableTypeNotFound => 'テーブルの種類が見つかりません';

  @override
  String get parentTableNotFoundForRow => 'この行のテーブルが見つかりません';

  @override
  String get parentTableNotFoundForAiBatch => 'AIの一括変更の対象テーブルが見つかりません';

  @override
  String get typeName => '種類名';

  @override
  String get useUpToCharactersForTheType => '種類名は24文字以内で入力してください';

  @override
  String get addAtLeastOneField => 'フィールドを1つ以上追加してください';

  @override
  String get fieldNamesCannotBeEmptyOrBegin =>
      'フィールド名を空にしたり、前後に空白を含めたりすることはできません';

  @override
  String get fieldNamesMustBeUnique => 'フィールド名が重複しています';

  @override
  String requiresAtLeastOneOption(Object v0) {
    return '「$v0」に選択肢を1つ以上追加してください';
  }

  @override
  String optionsForCannotBeBlankOrBegin(Object v0) {
    return '「$v0」の選択肢は空欄にできません。前後の空白を削除してください';
  }

  @override
  String optionsForMustBeUnique(Object v0) {
    return '「$v0」の選択肢が重複しています';
  }

  @override
  String dataContainsAnUndefinedField(Object v0) {
    return '未定義のフィールド「$v0」が含まれています';
  }

  @override
  String isRequired(Object v0) {
    return '「$v0」を入力してください';
  }

  @override
  String get aFiniteNumber => '有限の数値';

  @override
  String get aValidDateYyyyMmDd => '有効な日付（yyyy-MM-dd）';

  @override
  String get aValidDateAndTimeYyyyMm => '有効な日時（yyyy-MM-dd HH:mm）';

  @override
  String get anExistingOption => '既存の選択肢';

  @override
  String get trueOrFalse => 'true または false';

  @override
  String mustBe(Object v0, Object v1) {
    return '「$v0」には$v1を指定してください';
  }

  @override
  String get memoryContent => 'メモリの内容';

  @override
  String get memoryType => 'メモリの種類';

  @override
  String get useUpToCharactersForTheTypeName => '種類名は20文字以内で入力してください';

  @override
  String get endDateCannotPrecedeStartDate => 'レポートの終了日は開始日以降にしてください';

  @override
  String get reportGenerationFailedTryAgain => 'レポートを生成できませんでした。もう一度お試しください';

  @override
  String get weeklyReport => '週次レポート';

  @override
  String get monthlyReport => '月次レポート';

  @override
  String get report => 'レポート';

  @override
  String get investing => '株式投資';

  @override
  String get archives => '資料室';

  @override
  String get family => '家庭';

  @override
  String get work => '仕事';

  @override
  String get overview => '## 今期の概要';

  @override
  String scope(Object v0) {
    return '対象期間は$v0です。';
  }

  @override
  String get recordIdsCannotBeEmptyOrDuplicated =>
      '記録IDを空欄にしたり重複させたりすることはできません';

  @override
  String isRequiredRequiretext(Object v0) {
    return '$v0を入力してください';
  }

  @override
  String get taskIdAlreadyExists => 'タスクIDはすでに存在します';

  @override
  String get quotaExhausted => '利用枠を使い切りました';

  @override
  String get tooManyRequests => 'リクエストが多すぎます';

  @override
  String get invalidKey => 'キーが無効です';

  @override
  String get accessDenied => 'アクセス権限がありません';

  @override
  String get modelUnavailable => 'モデルを利用できません';

  @override
  String get serviceTemporarilyUnavailable => 'サービスを一時的に利用できません';

  @override
  String get alwaysAsk => '毎回確認';

  @override
  String get askBeforeTheAiChangesTasksOr => 'AIがタスクやテーブルに書き込む前に確認します';

  @override
  String get smartConfirmation => 'スマート確認';

  @override
  String get applyTaskAdditionsEditsAndCompletionsImmediately =>
      'タスクの追加、編集、完了はすぐに反映し、削除とテーブルへの書き込みは確認します';

  @override
  String get runAutomatically => '自動実行';

  @override
  String get applyTaskChangesAndKeepAHistory =>
      'タスクへの変更を自動で適用し、履歴に残します。テーブルへの書き込みは確認します';

  @override
  String get kimiCodeSubscription => 'Kimi Code 開発者向けプラン';

  @override
  String get kimiKHighspeed => 'Kimi K2.8 高速';

  @override
  String get glmCodingPlanSubscription => 'GLM Coding Plan';

  @override
  String get thisPlanIsRestrictedToSupportedCoding =>
      '指定の開発ツール専用のプランです。他のクライアントでは利用制限や停止の対象になる場合があります。';

  @override
  String get deepseekPlatform => 'DeepSeek Platform';

  @override
  String get kimiPlatform => 'Kimi Platform';

  @override
  String get zhipuGlmPlatform => '智譜 GLM Platform';

  @override
  String get zhipuGlm => '智譜 GLM';

  @override
  String get openaiCompatibleApi => 'OpenAI互換API';

  @override
  String get fact => '事実';

  @override
  String get preference => '好み';

  @override
  String get event => '出来事';

  @override
  String get profile => 'プロフィール';

  @override
  String get active => '有効';

  @override
  String get expired => '期限切れ';

  @override
  String get intentRecognition => '意図の判定';

  @override
  String get chat => 'チャット';

  @override
  String get reportGeneration => 'レポート生成';

  @override
  String get screenshotAnalysis => 'スクリーンショット分析';

  @override
  String stepsStepprogress(Object v0, Object v1) {
    return 'ステップ $v0/$v1';
  }

  @override
  String dueEarlierUnfinished(Object v0, Object v1, Object v2, Object v3) {
    return '$v0月$v1日の期限は$v2件、前日までの未完了は$v3件です。';
  }

  @override
  String scheduledSnapshotOpenForTheLatest(Object v0) {
    return '$v0予約時点の内容です。開くと最新の状況を確認できます。';
  }

  @override
  String get taskReminder => 'タスクのリマインダー';

  @override
  String get dailyTaskDigest => '今日のタスクのまとめ';

  @override
  String get unknownVersion => '不明なバージョン';

  @override
  String get restoreBaseVersion => 'ベースバージョンに戻す';

  @override
  String patchP(Object v0) {
    return 'パッチ P$v0';
  }

  @override
  String get exitReorderMode => '並べ替えを終了';

  @override
  String get reorderCategories => 'カテゴリを並べ替え';

  @override
  String get finishReordering => '並べ替えを完了';

  @override
  String get inUse => '使用中';

  @override
  String get allCategoriesArchived => 'すべてのカテゴリがアーカイブされています';

  @override
  String get noCategories => 'カテゴリはありません';

  @override
  String get createSampleCategories => 'サンプルカテゴリを作成';

  @override
  String get createsInvestingArchivesAndFamily => '株式投資、資料室、家庭を作成します';

  @override
  String get archivedTapToCollapse => 'アーカイブ済み、タップで閉じる';

  @override
  String get archivedTapToExpand => 'アーカイブ済み、タップで展開';

  @override
  String archived(Object v0) {
    return 'アーカイブ済み $v0';
  }

  @override
  String get categoryMoveHint => 'ハンドルをタップして移動先を選ぶか、ドラッグします。';

  @override
  String get dropOntoATopLevelRowTo => '最上位カテゴリに重ねるとサブカテゴリになります。';

  @override
  String get upToTwoCategoryLevels => 'カテゴリは2階層までです';

  @override
  String restoredOpenarchivedactions(Object v0) {
    return '「$v0」を復元しました';
  }

  @override
  String archivedAndHiddenWhenCreatingTasks(Object v0) {
    return '「$v0」をアーカイブしました。新規タスクの候補から外れます';
  }

  @override
  String deletedEditcategory(Object v0) {
    return '「$v0」を削除しました';
  }

  @override
  String get completionRateUnknown => '完了率は不明です';

  @override
  String completeSemanticslabel(Object v0) {
    return '完了率 $v0%';
  }

  @override
  String archivedCategoryTasksDoubleTapForRestore(Object v0, Object v1) {
    return 'アーカイブ済みカテゴリ、$v0、タスク$v1件。ダブルタップで復元オプションを表示';
  }

  @override
  String subcategoryTasks(Object v0, Object v1, Object v2) {
    return 'サブカテゴリ、$v0、タスク$v1件、$v2';
  }

  @override
  String categoryTasks(Object v0, Object v1, Object v2) {
    return 'カテゴリ、$v0、タスク$v1件、$v2';
  }

  @override
  String get subcategoriesExpanded => '、サブカテゴリを展開中';

  @override
  String get subcategoriesCollapsed => '、サブカテゴリを折りたたみ中';

  @override
  String get doubleTapToEditHoldAndDrag => '。ダブルタップで編集、長押しで並べ替えモードに切り替えます。';

  @override
  String get collapseSubcategories => 'サブカテゴリを閉じる';

  @override
  String get expandSubcategories => 'サブカテゴリを展開';

  @override
  String itemsStats(Object v0) {
    return '$v0件 —';
  }

  @override
  String itemsStats2(Object v0) {
    return '$v0件';
  }

  @override
  String moreActionsFor(Object v0) {
    return '$v0のその他の操作';
  }

  @override
  String itemsBuild(num v0) {
    return '$v0件';
  }

  @override
  String get advanced => '上級';

  @override
  String get couldntReplyTryAgain => '返信できませんでした。もう一度お試しください';

  @override
  String get couldntRefreshLocalChatsShowingTheLast =>
      'チャットを更新できませんでした。前回の内容を表示しています。';

  @override
  String get reload => '再読み込み';

  @override
  String get renameChat => 'チャット名を変更';

  @override
  String get save => '保存';

  @override
  String get deleteThisChat => 'このチャットを削除しますか？';

  @override
  String get tasksCreatedInThisChatWillBe => '作成したタスクは保持されます。';

  @override
  String get deleteChat => 'チャットを削除';

  @override
  String homeMorning(Object v0) {
    return '$v0さん、おはようございます';
  }

  @override
  String homeAfternoon(Object v0) {
    return '$v0さん、こんにちは';
  }

  @override
  String homeEvening(Object v0) {
    return '$v0さん、こんばんは';
  }

  @override
  String homeHello(Object v0) {
    return '$v0さん、こんばんは';
  }

  @override
  String get homePrompt => '何から始めましょうか？';

  @override
  String get replyIncomplete => '返信が完了していません';

  @override
  String get voiceInputInterrupted => '音声入力が中断されました';

  @override
  String get couldntStartVoiceInput => '音声入力を開始できませんでした';

  @override
  String get transcriptIsTooLongSplitItInto => '音声が長すぎます。複数に分けてください。';

  @override
  String get couldntHearThatTryAgain => '聞き取れませんでした。もう一度お話しください';

  @override
  String get recognitionTimedOutTryAgain => '認識がタイムアウトしました。もう一度お話しください';

  @override
  String get couldntSendYourTextIsSaved => '送信できませんでした。テキストは保持されています';

  @override
  String get openDeviceSettings => '設定を開く';

  @override
  String get allowMicrophoneAccessInSystemSettings =>
      'システム設定でマイクへのアクセスを許可してください';

  @override
  String get selectedLanguageIsUnavailable => '選択した言語に対応していません';

  @override
  String get thisRecognizerDoesNotSupportOnDevice =>
      'この認識エンジンは端末内での認識に対応していません。オンライン認識には切り替えません。';

  @override
  String get couldntConnectToSpeechService => '音声サービスに接続できませんでした';

  @override
  String get microphoneInUse => 'マイクは使用中です';

  @override
  String get recordingInterrupted => '録音が中断されました';

  @override
  String get voiceInputUnavailable => '音声入力を利用できません';

  @override
  String get notSentTryAgain => '送信できませんでした。もう一度お試しください';

  @override
  String get answered => '回答済み';

  @override
  String get chatContinued => 'チャットを再開しました';

  @override
  String get addToYourAnswer => '回答を補足';

  @override
  String get collapseAdditionalAnswer => '補足を閉じる';

  @override
  String get addAnAnswer => '回答を補足';

  @override
  String get collapse => '折りたたむ';

  @override
  String get otherAnswer => 'その他の回答';

  @override
  String get confirmAnswer => '回答を確定';

  @override
  String get sending => '送信中';

  @override
  String get send => '送信';

  @override
  String sendSelections(Object v0) {
    return '$v0件を送信';
  }

  @override
  String get undoTask => 'タスクの操作を取り消す';

  @override
  String get restoredToPending => 'タスクを未完了に戻しました';

  @override
  String get editTask => 'タスクを編集';

  @override
  String get previousPage => '前のページ';

  @override
  String get page => 'ページ番号';

  @override
  String get nextPage => '次のページ';

  @override
  String moreItems(Object v0) {
    return 'ほか$v0件';
  }

  @override
  String itemsRemoved(Object v0) {
    return '$v0件を削除しました';
  }

  @override
  String completeBuild(Object v0, Object v1) {
    return '$v0/$v1件完了';
  }

  @override
  String view(Object v0) {
    return '$v0を表示';
  }

  @override
  String get theTasksInThisListHaveBeen => 'このリストのタスクは削除されました';

  @override
  String get noTasksInThisRange => 'この範囲にタスクはありません';

  @override
  String taskBuild(Object v0, Object v1) {
    return '$v0のタスク：$v1';
  }

  @override
  String editTaskBuild(Object v0) {
    return 'タスクを編集：$v0';
  }

  @override
  String get scrollToLatest => '最新のメッセージに移動';

  @override
  String get schedule => '予定';

  @override
  String get data => 'データ';

  @override
  String get memory => 'メモリ';

  @override
  String get settings => '設定';

  @override
  String get collapseCategories => 'カテゴリを閉じる';

  @override
  String get expandCategories => 'カテゴリを展開';

  @override
  String get reorderCategoriesBuild => 'カテゴリの並べ替え';

  @override
  String get chatHistory => 'チャット履歴';

  @override
  String get chatDraft => '下書き';

  @override
  String get noChatsYet => 'チャットはありません';

  @override
  String get toggleLightOrDarkTheme => 'ライト／ダークモードを切り替え';

  @override
  String editCategorylist(Object v0) {
    return '$v0を編集';
  }

  @override
  String get promoteCategory => '最上位に移動';

  @override
  String categoryOrderPosition(int index, int count) {
    return '$count 件中 $index 件目';
  }

  @override
  String collapseSubcategoriesOf(Object v0) {
    return '$v0のサブカテゴリを折りたたむ';
  }

  @override
  String moveCategoryNamed(Object v0) {
    return '「$v0」を移動';
  }

  @override
  String expandSubcategoriesOf(Object v0) {
    return '$v0のサブカテゴリを展開';
  }

  @override
  String get yesterdayGroup => '昨日';

  @override
  String get lastDays => '過去7日間';

  @override
  String get earlier => 'それ以前';

  @override
  String get openMenu => 'メニューを開く';

  @override
  String get searchChatsAndTasks => 'チャットとタスクを検索';

  @override
  String get openDailyOverview => '今日の概要を開く';

  @override
  String get newChatBuild => '新しいチャット';

  @override
  String get chatOptions => 'チャットのオプション';

  @override
  String image(Object v0) {
    return '画像「$v0」：';
  }

  @override
  String get takeALookAtThisImage => 'この画像を確認してください';

  @override
  String get fileBeginningOnly => 'ファイルの先頭部分のみ送信します';

  @override
  String get shortenQuestionForFile => 'ファイルを含めるには質問を短くしてください';

  @override
  String contentTruncated(Object v0) {
    return '$v0\n…（長いため省略しました）';
  }

  @override
  String contentsOf(Object v0, Object v1) {
    return 'ファイル「$v0」の内容：\n$v1';
  }

  @override
  String contentsOfSubmitwithattachment(Object v0, Object v1, Object v2) {
    return '$v0\n\nファイル「$v1」の内容：\n$v2';
  }

  @override
  String get connectAnAccountInModelsAndUsage => '「モデルと利用枠」で先にアカウントを接続してください';

  @override
  String get addToChat => 'チャットに追加';

  @override
  String get takePhoto => '写真を撮る';

  @override
  String get chooseImage => '画像を選択';

  @override
  String get fileTooLargeImagesUpToMb =>
      'ファイルが大きすぎます。画像は10 MB、テキストは512 KBまでです。';

  @override
  String get couldntReadTheImageChooseAStatic =>
      '画像を読み込めません。静止画のPNGまたはJPEGを選択してください。';

  @override
  String get couldntReadTheFileTryAgain => 'ファイルを読み込めませんでした。もう一度お試しください。';

  @override
  String get holdToTranscribe => '長押しで文字起こし';

  @override
  String get askAnything => 'メッセージを入力…';

  @override
  String get holdToRecordReleaseToSend => '長押しで録音、離して送信';

  @override
  String get holdToTalk => '長押しして話す';

  @override
  String get stopGenerating => '生成を停止';

  @override
  String get sendMessage => 'メッセージを送信';

  @override
  String get switchToKeyboard => 'キーボード入力に切り替え';

  @override
  String get switchToVoice => '音声入力に切り替え';

  @override
  String get attachmentsAndModels => '添付ファイルとモデル';

  @override
  String get addAttachment => '添付ファイルを追加';

  @override
  String attachmentToSend(Object v0) {
    return '送信予定の添付ファイル：$v0';
  }

  @override
  String get removeAttachment => '添付ファイルを削除';

  @override
  String tomorrowFormatdue(Object v0) {
    return '明日 $v0';
  }

  @override
  String dayAfterTomorrow(Object v0) {
    return '明後日 $v0';
  }

  @override
  String formattedValueExportlabel(Object v0, Object v1, Object v2) {
    return '$v0月$v1日 $v2';
  }

  @override
  String get monFormatrelative => '月曜';

  @override
  String get tueFormatrelative => '火曜';

  @override
  String get wedFormatrelative => '水曜';

  @override
  String get thuFormatrelative => '木曜';

  @override
  String get friFormatrelative => '金曜';

  @override
  String get satFormatrelative => '土曜';

  @override
  String get sun => '日曜';

  @override
  String get stopped => '停止しました';

  @override
  String get thinking => '考えています…';

  @override
  String get connectModel => 'モデルを接続';

  @override
  String get chooseModel => 'モデルを選択';

  @override
  String chooseModelBuild(Object v0) {
    return 'モデルを選択、$v0';
  }

  @override
  String get couldntLoadModelSettings => 'モデル設定を読み込めません';

  @override
  String get couldntSwitchModelsTurnAutomaticFallbackBack =>
      'モデルを切り替えられませんでした。自動切り替えを再度オンにしてください';

  @override
  String get couldntSwitchTryAgainLater => '切り替えられません。しばらくしてからお試しください';

  @override
  String get backToProviders => 'プロバイダ一覧に戻る';

  @override
  String get automaticFallback => '自動切り替え';

  @override
  String get addModelAccount => 'モデルのアカウントを追加';

  @override
  String get manageAccounts => 'アカウントを管理';

  @override
  String account(Object v0) {
    return 'アカウント $v0 ';
  }

  @override
  String get accountRemovedGoBackAndChooseAnother =>
      'アカウントは削除されました。戻って選び直してください';

  @override
  String get deepThinking => '深く考える';

  @override
  String get voiceInputFailedYourTranscriptIsSaved =>
      '音声入力に失敗しました。文字は下書きに残っています。';

  @override
  String get taskUndone => 'このタスクの操作を取り消しました';

  @override
  String get theTaskChangedAndCannotBeRestored => '内容が変更されたため、タスクを復元できません';

  @override
  String completedToggledone(Object v0) {
    return '$v0を完了しました';
  }

  @override
  String get updatedEdittodo => '変更しました';

  @override
  String get nextWeekBuild => '来週';

  @override
  String get preparingMicrophone => '録音を準備中';

  @override
  String get recording => '録音中';

  @override
  String get transcribingAudio => '音声を認識中';

  @override
  String get voiceReadyToSend => '送信待ちの音声';

  @override
  String get sendingVoiceInput => '音声を送信中';

  @override
  String get typeAMessage => 'メッセージを入力';

  @override
  String get tapToTypeHoldToTranscribe => 'タップで入力、長押しで文字起こし';

  @override
  String get activateToDictateOrHoldToRecord => 'タップで音声入力を開始、または長押しで録音';

  @override
  String get activateToFinishRecordingAndSendThe => 'タップで録音を終了し、認識後に送信';

  @override
  String get cancelVoiceInputOrSwitchToThe => '音声入力をキャンセルするか、キーボードに切り替えられます';

  @override
  String get preparingToRecord => '録音を準備';

  @override
  String get releaseToCancel => '離してキャンセル';

  @override
  String get releaseToEdit => '離して編集';

  @override
  String get recordingStoppedReleaseToSend => '録音が終了しました。離して送信';

  @override
  String get releaseToSend => '離して送信';

  @override
  String get transcribing => '認識中';

  @override
  String get sendingShortly => 'まもなく送信';

  @override
  String get endRecording => '録音を終了';

  @override
  String get voiceInput => '音声入力';

  @override
  String get listening => '聞き取り中…';

  @override
  String get cancelVoiceInput => '音声入力をキャンセル';

  @override
  String get editTranscript => '文字起こしを編集';

  @override
  String get offlineSpeechRecognition => 'オフライン音声認識';

  @override
  String get offlineModelReady => 'オフラインモデルの準備完了';

  @override
  String get startVoiceInput => '音声入力を開始';

  @override
  String get transcribesOnThisDeviceWithTheBuilt => '内蔵モデルを使い、端末内で文字起こしします。';

  @override
  String get installingTheBuiltInOfflineModel => '内蔵のオフラインモデルをインストール中…';

  @override
  String downloadAboutMb(Object v0) {
    return 'ダウンロード（約$v0 MB）';
  }

  @override
  String get cancelDownload => 'ダウンロードをキャンセル';

  @override
  String get retryDownload => 'ダウンロードを再試行';

  @override
  String get reinstallBuiltInModel => '内蔵モデルを再インストール';

  @override
  String get installBuiltInOfflineModel => '内蔵のオフラインモデルをインストール';

  @override
  String downloadInsteadAboutMb(Object v0) {
    return 'ダウンロードに切り替え（約$v0 MB）';
  }

  @override
  String downloadedOfMb(Object v0, Object v1) {
    return '$v0 / $v1 MB ダウンロード済み';
  }

  @override
  String modelsAndUsage(Object v0) {
    return 'モデルと利用枠、$v0';
  }

  @override
  String get remainingBuild => '残り';

  @override
  String get closeSearch => '検索を閉じる';

  @override
  String get noResults => '検索結果はありません';

  @override
  String get goToChat => 'チャットへ';

  @override
  String get analysisDiscarded => '今回の分析結果を破棄しました';

  @override
  String get chooseFromPhotos => '写真から選択';

  @override
  String get rowAdded => '行を追加しました';

  @override
  String exportedRowsTo(Object v0, Object v1) {
    return '$v0行を書き出しました $v1';
  }

  @override
  String get exportFileSaved => 'ファイルを保存しました';

  @override
  String exportRowsSaved(Object v0) {
    return '$v0 件のレコードを保存しました';
  }

  @override
  String get exportPosterSaved => 'ポスターを保存しました';

  @override
  String get exportFailedTryAgain => '書き出せませんでした。もう一度お試しください';

  @override
  String get changeType => '種類を変更';

  @override
  String get manageFields => 'フィールドを管理';

  @override
  String get exportCsv => 'CSVを書き出す';

  @override
  String get archiveThisTable => 'このテーブルをアーカイブしますか？';

  @override
  String get archivedTablesGroup => 'アーカイブ済み';

  @override
  String restoreTableNamed(String name) {
    return 'データ表「$name」を復元';
  }

  @override
  String get archivedTablesAreHiddenFromTheList =>
      'データと記録は保持されます。「アーカイブ済み」からこの表を復元できます。';

  @override
  String get deleteTable => 'テーブルを削除';

  @override
  String get deleteThisTable => 'このテーブルを削除しますか？';

  @override
  String get youCanUndoTheDeletion => '削除後も取り消して復元できます。';

  @override
  String alsoDeletesRowsYouCanUndoThe(Object v0) {
    return '$v0行の記録も削除します。削除後も取り消して復元できます。';
  }

  @override
  String renamedTo(Object v0) {
    return '「$v0」に名前を変更しました';
  }

  @override
  String get source => '作成元';

  @override
  String get addedByMe => '自分が入力';

  @override
  String get addedByAi => 'AIが入力';

  @override
  String get recentlyUpdatedFirst => '更新が新しい順';

  @override
  String get firstFieldAZ => '最初のフィールドの昇順';

  @override
  String get firstFieldZA => '最初のフィールドの降順';

  @override
  String get couldntLoadRecords => '記録を読み込めませんでした';

  @override
  String get shortenRecordQuery => '検索キーワードを短くしてください';

  @override
  String get noMatchingRecords => '一致する記録はありません';

  @override
  String noResultsFor(Object v0) {
    return '「$v0」が見つかりません';
  }

  @override
  String get adjustTheFiltersOrTryAnotherKeyword => '絞り込み条件かキーワードを変更してください';

  @override
  String get clearFilters => '絞り込みを解除';

  @override
  String results(Object v0) {
    return '検索結果 $v0件';
  }

  @override
  String get loadMore => 'さらに読み込む';

  @override
  String get tableUnavailable => 'テーブルが見つかりません';

  @override
  String get itMayHaveBeenArchivedOrDeleted => 'アーカイブまたは削除された可能性があります';

  @override
  String get backToList => '一覧に戻る';

  @override
  String get tableSettings => 'テーブル設定';

  @override
  String get importScreenshot => 'スクリーンショットから読み込む';

  @override
  String get newRow => '行を作成';

  @override
  String rows(num v0) {
    return '$v0行';
  }

  @override
  String get aiChangesAwaitingReview => 'AIの変更が確認待ちです';

  @override
  String get searchRows => '行を検索';

  @override
  String get filter => '絞り込み';

  @override
  String get noDataYet => 'データはありません';

  @override
  String get createARow => '行を追加';

  @override
  String get changeHistory => '変更履歴';

  @override
  String get copyRow => 'この行をコピー';

  @override
  String get rowCopied => '行をコピーしました';

  @override
  String get deleteThisRow => 'この行を削除しますか？';

  @override
  String willBeDeletedYouCanReviewIt(Object v0) {
    return '「$v0」を削除します。変更履歴で確認できます。';
  }

  @override
  String get recordBuild => '記録';

  @override
  String get untitled => '（名称未設定）';

  @override
  String createdCreatetable(Object v0) {
    return '「$v0」を作成しました';
  }

  @override
  String get createFromTemplate => 'テンプレートから作成';

  @override
  String createFromTemplateShowtemplates(Object v0) {
    return 'テンプレートから作成：$v0';
  }

  @override
  String fields(num v0) {
    return '$v0フィールド';
  }

  @override
  String get dataTables => 'データテーブル';

  @override
  String tables(num v0) {
    return 'テーブル$v0件';
  }

  @override
  String get recentlyUpdated => '最近の更新';

  @override
  String get noMatchingTables => '一致するテーブルはありません';

  @override
  String get noTablesYet => 'テーブルはまだありません';

  @override
  String get newTable => 'テーブルを作成';

  @override
  String get searchTables => 'テーブルを検索';

  @override
  String fieldsRows(Object v0, Object v1, Object v2) {
    return '$v0フィールド、$v1行 $v2';
  }

  @override
  String fieldsRowsAiChangesToReview(
    Object v0,
    Object v1,
    Object v2,
    Object v3,
  ) {
    return '$v0、$v1フィールド、$v2行、AIの変更$v3件が確認待ち';
  }

  @override
  String fieldsRowsBuild(Object v0, Object v1, Object v2) {
    return '$v0、$v1フィールド、$v2行';
  }

  @override
  String csvExported(Object v0) {
    return 'CSVを書き出しました $v0';
  }

  @override
  String get copyTableStructure => 'テーブル構成をコピー';

  @override
  String copy(Object v0) {
    return '$v0のコピー';
  }

  @override
  String createdCopy(Object v0) {
    return '「$v0」を複製しました';
  }

  @override
  String get archivedTablesAreHiddenArchiveATable =>
      'データと記録は保持されます。「アーカイブ済み」からこの表を復元できます。';

  @override
  String archivedShowcontextsheet(Object v0) {
    return '「$v0」をアーカイブしました';
  }

  @override
  String get addRow => '行を追加';

  @override
  String get discardThisAnalysis => '今回の分析結果を破棄しますか？';

  @override
  String get includesOneDeletionDiscardingRemovesThisAi =>
      '削除が1件含まれます。破棄すると、今回のAIの分析結果は保存されません。';

  @override
  String get discard => '破棄';

  @override
  String aiProposesChanges(Object v0) {
    return 'AIによる変更案 $v0件';
  }

  @override
  String get viewSource => '作成元を表示';

  @override
  String from(Object v0) {
    return '作成元：$v0 ›';
  }

  @override
  String applySelected(Object v0) {
    return '選択項目を適用（$v0）';
  }

  @override
  String get deselect => '選択を解除';

  @override
  String get selectLabelBuild => '選択';

  @override
  String aiAddedRows(Object v0) {
    return 'AIが$v0行を追加しました';
  }

  @override
  String aiMadeChanges(Object v0) {
    return 'AIが$v0か所を更新しました';
  }

  @override
  String get undoneChangesReverted => '変更を取り消しました';

  @override
  String get aiEdits => 'AIによる書き込み';

  @override
  String aiChangesAwaitingReviewBuild(Object v0) {
    return 'AIの変更$v0件が確認待ちです';
  }

  @override
  String review(Object v0) {
    return '確認待ち $v0';
  }

  @override
  String get confirm => '確認';

  @override
  String chooseType(Object v0) {
    return '種類を選択 $v0';
  }

  @override
  String typeBuild(Object v0) {
    return '種類：$v0';
  }

  @override
  String get aiIsUnsurePleaseVerify => '認識が不確かです。確認してください';

  @override
  String get enterText => '内容を入力';

  @override
  String get enterANumber => '数値を入力してください';

  @override
  String get clear => '消去';

  @override
  String get currency => '金額';

  @override
  String get boolean => '真偽値';

  @override
  String get deletionUnavailable => '削除できません';

  @override
  String get tooManyRecordsUseThisFieldTo => 'このフィールドを使う記録が多いため、ここでは削除できません';

  @override
  String get gotIt => '了解';

  @override
  String deleteField(Object v0) {
    return 'フィールド「$v0」を削除しますか？';
  }

  @override
  String get thisFieldHasNoValues => 'このフィールドに入力済みのデータはありません。';

  @override
  String alsoClearsThisFieldInRows(Object v0) {
    return '$v0行の記録からこのフィールドの値を削除します。';
  }

  @override
  String get fieldDeleted => 'フィールドを削除しました';

  @override
  String get enterOneOfTheOptions => '選択肢のいずれかを入力';

  @override
  String enterAnOptionEG(Object v0) {
    return '選択肢から入力（例：$v0）';
  }

  @override
  String get eG => '例：3.5';

  @override
  String get eGBackfillhint => '例：1250.00';

  @override
  String get defaultForExistingRecords => '既存の記録に設定する初期値';

  @override
  String tableInputTooLong(Object v0) {
    return '$v0 文字以内で入力してください';
  }

  @override
  String tableColumnLimit(Object v0) {
    return '1 つの表に追加できる項目は $v0 件までです';
  }

  @override
  String tableOptionLimit(Object v0) {
    return '選択肢は $v0 件まで追加できます';
  }

  @override
  String tableOptionLength(Object v0) {
    return '選択肢はそれぞれ $v0 文字以内で入力してください';
  }

  @override
  String tableBackfillLimit(Object v0) {
    return '一度に初期値を設定できるのは $v0 行までです。必須をオフにすると空の列を追加できます。';
  }

  @override
  String get tableOptionSeparators => 'カンマまたは改行で区切ってください';

  @override
  String get fieldNameIsRequired => 'フィールド名を入力してください';

  @override
  String get provideAtLeastOneCommaSeparatedOption => 'カンマ区切りで選択肢を1つ以上入力してください';

  @override
  String get fieldAdded => 'フィールドを追加しました';

  @override
  String fieldsBuildfieldlist(Object v0) {
    return 'フィールド $v0件';
  }

  @override
  String get noFieldsYet => 'フィールドはありません';

  @override
  String get addFieldBuildfieldlist => 'フィールドを追加';

  @override
  String get fieldNameBuildaddform => 'フィールド名';

  @override
  String get options => '選択肢';

  @override
  String get commaSeparated => 'カンマ区切り';

  @override
  String optionsBuildaddform(num v0) {
    return '選択肢$v0件';
  }

  @override
  String get unitOptional => '単位（任意）';

  @override
  String get eGSharesMinutes => '例：株、分';

  @override
  String get decimalPlaces => '小数点以下の桁数';

  @override
  String get setADefaultForExistingRecords => '既存の記録に初期値を設定';

  @override
  String appliesToAllExistingRows(Object v0) {
    return '既存の全$v0行に適用します';
  }

  @override
  String renameBuild(Object v0) {
    return '「$v0」の名前を変更';
  }

  @override
  String deleteLabelBuild2(Object v0) {
    return '「$v0」を削除';
  }

  @override
  String get renameField => 'フィールド名を変更';

  @override
  String get justNow => 'たった今';

  @override
  String minAgo(Object v0) {
    return '$v0分前';
  }

  @override
  String get switchLabel => 'スイッチ';

  @override
  String get thisRow => 'この行';

  @override
  String get couldntLoadChangeHistory => '変更履歴を読み込めません';

  @override
  String get noChangesYet => '変更履歴はありません';

  @override
  String get restoreThisVersion => 'この変更時点に戻しますか？';

  @override
  String restoresTheVersionFromTheRestoreWill(Object v0) {
    return '$v0時点の状態に戻します。この操作も履歴に残ります。';
  }

  @override
  String restoresTheVersionFromAndUndoesLater(Object v0, Object v1) {
    return '$v0時点に戻し、それ以降の変更$v1件を取り消します。この操作も履歴に残ります。';
  }

  @override
  String get restoreVersion => 'この時点に戻す';

  @override
  String restoredTheVersionFrom(Object v0) {
    return '$v0時点の状態に戻しました';
  }

  @override
  String get me => '自分';

  @override
  String get createdThisRow => '行を作成';

  @override
  String get restoredThisRow => 'この行を復元しました';

  @override
  String openResultTable(Object name) {
    return 'テーブル「$name」を開く';
  }

  @override
  String openResultRow(Object name) {
    return 'レコード「$name」を開く';
  }

  @override
  String get deletedThisRow => '行を削除';

  @override
  String get viewOriginalImage => '元の画像を表示';

  @override
  String viewOriginal(Object v0) {
    return '$v0 元の画像を表示 ▸';
  }

  @override
  String get imageTooLargeChooseAPngOr =>
      '画像が大きすぎます。10 MB以下のPNGまたはJPEGを選ぶか、切り抜いてください。';

  @override
  String get couldntReadThisImageChooseAComplete =>
      '画像を読み込めません。破損していない静止画のPNGまたはJPEGを選択してください。';

  @override
  String get theOriginalAndItsCopyAreUnavailable =>
      '元の画像またはコピーが見つかりません。選び直してください。';

  @override
  String get thisImageIsLinkedToARecognition => 'この画像は認識履歴で使用しているため、削除できません。';

  @override
  String get couldntReadOrSaveTheImageExisting =>
      '画像を保存または読み込みできません。保存済みのデータは保持されています。';

  @override
  String get addTheClearlyIdentifiableRecordsToThis =>
      '画像から明確に読み取れる記録をこのテーブルに追加してください。不明な点は先に質問してください。';

  @override
  String imageStart(Object v0, Object v1) {
    return '画像「$v0」：$v1';
  }

  @override
  String get unavailableBuild => '利用できません';

  @override
  String targetTable(Object v0) {
    return '対象テーブル：$v0';
  }

  @override
  String get stopRecognition => '認識を停止';

  @override
  String get savedImages => '保存済みの画像';

  @override
  String get saved => '保存済み';

  @override
  String get incompleteFileChooseItAgain => 'ファイルが不完全です。選び直してください';

  @override
  String get removeUnusedImage => '未使用の画像を削除';

  @override
  String get retryReading => '読み込みを再試行';

  @override
  String get importInstructions => '読み込みの指示';

  @override
  String get addRecordsOrSpecifyWhichRecordsTo => '追加する記録、または更新する記録を指定';

  @override
  String get automaticImageRoutingNotice =>
      '画像対応モデルを自動で選び、画像を送信して、そのアカウントの利用枠を消費します。';

  @override
  String get theImageWillBeSentToThe => '画像は現在のモデルに送信され、アカウントの利用枠を消費します。';

  @override
  String get analyzeAndImport => '分析して読み込む';

  @override
  String get viewSourceImage => '元の画像を確認';

  @override
  String get thisRecordHasNoLinkedSourceImage => 'この記録にリンクされた画像はありません。';

  @override
  String get demoImagePlaceholder => '元画像のプレビュー';

  @override
  String get closeImage => '元の画像を閉じる';

  @override
  String get enterATableName => 'テーブル名を入力してください';

  @override
  String fieldsBuild(Object v0) {
    return 'フィールド（$v0）';
  }

  @override
  String deleteFieldBuild(Object v0) {
    return 'フィールド$v0を削除';
  }

  @override
  String get optionOneOptionTwo => '選択肢1\n選択肢2';

  @override
  String get enterUniqueOptionsOnePerLine => '異なる選択肢を1行ずつ入力してください';

  @override
  String get oneOptionPerLine => '1行につき1つの選択肢';

  @override
  String get invalidContentOrFieldFormatCheckAnd =>
      '内容またはフィールドの形式が無効です。確認してください';

  @override
  String get savingPleaseWait => '保存中です。しばらくお待ちください';

  @override
  String get recordNoLongerExists => 'この記録は見つかりません';

  @override
  String get backToTable => 'テーブルに戻る';

  @override
  String get recordDetails => '記録の詳細';

  @override
  String get equals => '等しい';

  @override
  String get containsRowFilterSheet => '含む';

  @override
  String get greaterThan => 'より大きい';

  @override
  String get atLeast => '以上';

  @override
  String get lessThan => 'より小さい';

  @override
  String get atMost => '以下';

  @override
  String enterANumberWithUpToDecimal(Object v0) {
    return '金額は小数点以下$v0桁以内の数値で入力してください';
  }

  @override
  String get addUpToFourFieldConditions => 'フィールド別の条件を最大4件まで追加できます';

  @override
  String conditions(Object v0) {
    return '条件 $v0件';
  }

  @override
  String get noFilterableFieldsInThisTable => '絞り込みに使えるフィールドはありません';

  @override
  String get addCondition => '条件を追加';

  @override
  String upToConditions(Object v0) {
    return '最大$v0件の条件';
  }

  @override
  String get applyFilters => '絞り込みを適用';

  @override
  String get removeCondition => 'この条件を削除';

  @override
  String get value => '値';

  @override
  String get clearDate => '日付を解除';

  @override
  String eGBuildvalueeditor(Object v0) {
    return '例：3.5（$v0）';
  }

  @override
  String get chooseDateAndTime => '日時を選択';

  @override
  String get holdingsPng => '持仓_0921.png';

  @override
  String get fromTheHoldingsScreenshotAddedSharesOf =>
      '保有株の画像から読み取りました。貴州茅台酒を200株買い増し、テンセントを300株新規購入。';

  @override
  String get kweichowMoutaiShares => '貴州茅台酒の保有数（株）';

  @override
  String get shares => '500株';

  @override
  String get kweichowMoutaiPrice => '貴州茅台酒の現在値';

  @override
  String get tencentAdded => 'テンセントを追加';

  @override
  String get tencentShares => 'テンセントの保有数（株）';

  @override
  String get sharesBuildplan => '300株';

  @override
  String get tencentCostBasis => 'テンセントの取得単価';

  @override
  String get tencent => 'テンセント';

  @override
  String get costBasis => '取得単価';

  @override
  String get receiptJpg => '接收单_0923.jpg';

  @override
  String get extractedAnArchiveReceiptFromThePhoto =>
      '受領票の写真から受領記録を1件読み取りました。冊数は判読が困難です。';

  @override
  String get analysisOfReceiptJpg => 'スクリーンショット「接收单_0923.jpg」の分析';

  @override
  String get archiveId => '資料番号';

  @override
  String get titleBuildplan => '件名';

  @override
  String get planningRecordsTransferredByTheHousingBureau => '住宅建設局から移管された計画資料';

  @override
  String get volumesBuildplan => '冊数';

  @override
  String get transferringAgency => '移管元';

  @override
  String get municipalHousingBureau => '市住宅建設局';

  @override
  String get yearBuildplan => '年度';

  @override
  String get receivedDate => '受領日';

  @override
  String get classification => '機密区分';

  @override
  String get internal => '内部用';

  @override
  String get digitized => 'デジタル化済み';

  @override
  String get recordFromScreenshot => 'スクリーンショットから読み取った記録';

  @override
  String get screenshotPng => '截图_0923.png';

  @override
  String get foundARecordInTheScreenshotConfirm =>
      '画像から記録を1件読み取りました。確認後に保存します。';

  @override
  String get analysisOfScreenshotPng => 'スクリーンショット「截图_0923.png」の分析';

  @override
  String importScreenshotBuild(Object v0) {
    return '画像から読み込み $v0';
  }

  @override
  String get cancelImageAnalysis => '画像の分析をキャンセル';

  @override
  String get startAnalysis => '分析を開始';

  @override
  String get chooseAgain => '選び直す';

  @override
  String get extractionComplete => '読み取り完了';

  @override
  String get uploadingImage => '画像をアップロード中…';

  @override
  String get readingImage => 'AIが画像を読み取り中…';

  @override
  String get takingLongerThanExpected => '分析に時間がかかっています…';

  @override
  String get monthlyCredits => '毎月のポイント';

  @override
  String credits(Object v0) {
    return '$v0ポイント';
  }

  @override
  String get modelAccess => 'モデル接続';

  @override
  String get context => 'コンテキスト';

  @override
  String get yourOwnApiKey => '自分のAPIキー';

  @override
  String get shortContext => '短いコンテキスト';

  @override
  String get yearlyBuild => '年払い';

  @override
  String get monthlyBuild2 => '月払い';

  @override
  String get toworkMembership => 'ToWork メンバーシップ';

  @override
  String get closeMembership => 'プラン画面を閉じる';

  @override
  String membershipMoreCredits(String name, String amount) {
    return '$name より毎月 $amount ポイント多く利用可能';
  }

  @override
  String membershipFewerCredits(String name, String amount) {
    return '$name より毎月 $amount ポイント少なくなります';
  }

  @override
  String get membershipSessionNotice => '今回のセッションのみ有効です。料金は発生しません。';

  @override
  String categoryPendingCount(int count) {
    return '未完了 $count 件';
  }

  @override
  String get categoryWithChildren => 'サブカテゴリを含む';

  @override
  String get membershipChoosePlan => 'プランを選択';

  @override
  String membershipAnnualSaving(int amount) {
    return '年間 ¥$amount お得';
  }

  @override
  String get currentPlan => '現在のプラン';

  @override
  String switchTo(Object v0) {
    return '$v0に変更';
  }

  @override
  String selectLabelBuild2(Object v0) {
    return '$v0を選択';
  }

  @override
  String get dismissSuccessAnimation => 'アニメーションを閉じる';

  @override
  String membership(Object v0) {
    return '$v0メンバー';
  }

  @override
  String get planChanged => 'プランを変更しました';

  @override
  String creditsPerMonth(Object v0) {
    return '毎月$v0ポイント';
  }

  @override
  String membershipBadge(Object v0) {
    return '$v0のメンバーバッジ';
  }

  @override
  String get memoryIsPausedResumeItInSettings => 'メモリは一時停止中です。設定で再開してください';

  @override
  String get invalidContentOrType => '内容または種類が無効です';

  @override
  String get couldntSaveTryAgain => '保存できませんでした。もう一度お試しください';

  @override
  String get resumeMemoryToAddAnItem => 'メモリ一時停止中は追加できません';

  @override
  String get remembered => '記憶しました';

  @override
  String get updatedOpeneditor => '更新しました';

  @override
  String get rememberAgain => 'もう一度記憶する';

  @override
  String get originalChatNoLongerExists => '元のチャットが見つかりません';

  @override
  String get memoryRestored => 'メモリを復元しました';

  @override
  String get memoryCleared => 'メモリをすべて消去しました';

  @override
  String get memoryLibrary => 'メモリ';

  @override
  String get onLabel => 'オン';

  @override
  String memoryOffModeIs(Object v0) {
    return 'メモリの一時停止、現在$v0';
  }

  @override
  String get moreActions => 'その他の操作';

  @override
  String get couldntLoadMemories => 'メモリを読み込めませんでした';

  @override
  String get searchMemories => 'メモリを検索';

  @override
  String get newMemory => 'メモリを追加';

  @override
  String get memoryIsOffNewChatsWontAdd => 'メモリを一時停止中です。新しいチャットの内容は記憶しません';

  @override
  String get resumeMemory => 'メモリを再開';

  @override
  String get noMemoriesYet => 'メモリはまだありません';

  @override
  String get noMatchingMemories => '該当するメモリはありません';

  @override
  String hrAgo(Object v0) {
    return '$v0時間前';
  }

  @override
  String daysAgo(Object v0) {
    return '$v0日前';
  }

  @override
  String memoryConfidence(Object v0, Object v1, Object v2) {
    return '$v0のメモリ、$v1、確信度$v2';
  }

  @override
  String get expiredBuild => '、期限切れ';

  @override
  String doubleTapToExpandHoldForActions(Object v0) {
    return '$v0。ダブルタップで展開、長押しで操作。';
  }

  @override
  String get extractedByAi => 'AIが抽出';

  @override
  String get manual => '手動';

  @override
  String get pendingReview => '確認待ち';

  @override
  String confidence(Object v0) {
    return '確信度 $v0';
  }

  @override
  String expiresInDays(int v0) {
    return '$v0日後に期限切れ';
  }

  @override
  String openSourceChat(Object v0) {
    return '元のチャット$v0へ移動';
  }

  @override
  String fromChatShowmemorydetailsheet(Object v0) {
    return 'チャット「$v0」から';
  }

  @override
  String formattedValueDate(Object v0, Object v1, Object v2) {
    return '$v0年$v1月$v2日';
  }

  @override
  String get memoryDetails => 'メモリの詳細';

  @override
  String get addedManually => '手動で追加';

  @override
  String get confidenceShowmemorydetailsheet => '確信度';

  @override
  String get retention => '有効期間';

  @override
  String get noExpiration => '無期限';

  @override
  String get memoryExpiresToday => '本日失効';

  @override
  String memoryExpiredOn(Object v0) {
    return '$v0に失効済み';
  }

  @override
  String memoryExpiresOn(Object v0) {
    return '$v0に失効';
  }

  @override
  String get viewOriginalChat => '元のチャットを表示';

  @override
  String get copyShowmemorydetailsheet => 'コピー';

  @override
  String get longTerm => '長期';

  @override
  String get editMemory => 'メモリを編集';

  @override
  String get memoryRetention => 'メモリの有効期間';

  @override
  String get customDate => '日付を指定';

  @override
  String get chatBuild => 'チャット';

  @override
  String memoryBuild(Object v0, Object v1) {
    return 'メモリ：$v0、$v1';
  }

  @override
  String get moreFilters => 'その他の絞り込み';

  @override
  String get memoryRules => 'メモリのルール';

  @override
  String get clearAllMemories => 'すべてのメモリを消去';

  @override
  String get theAiRemembersInformationYouMentionThat =>
      'AI が抽出したメモリは受信箱に入ります。確認すると検索や会話で使えます。';

  @override
  String get longTermPreferences => '長期的な好み';

  @override
  String get leadWithTheConclusion => '結論から答えてほしい';

  @override
  String get recurringWorkflows => '定型の手順';

  @override
  String get groupWeeklyReportsByProject => '週次レポートはプロジェクト別にまとめる';

  @override
  String get responsibilities => '担当業務';

  @override
  String get iHandleContractApprovals => '契約の承認を担当している';

  @override
  String get projectAgreements => 'プロジェクトの取り決め';

  @override
  String get useTheSignedVersionForAcceptance => '検収には署名済みの書類を使う';

  @override
  String get terminology => '用語の別名';

  @override
  String get northMeansTheNorthChinaProjectTeam => '「北地区」は華北プロジェクトチームのこと';

  @override
  String get corrections => '訂正した事実';

  @override
  String get weeklyReportsAreNowDueOnThursdays => '週次レポートの提出を木曜日に変更した';

  @override
  String get youCanPauseMemoryAtAnyTime => 'メモリはいつでも一時停止できます。';

  @override
  String get copyContent => '内容をコピー';

  @override
  String get deleteThisMemory => 'このメモリを削除しますか？';

  @override
  String get theAiWillNoLongerRememberIt => 'AIは今後この情報を使いません。';

  @override
  String get pauseMemory => 'メモリを一時停止';

  @override
  String get newChatsWontAddMemoriesExistingMemories =>
      '新しいチャットからの記憶を停止します。既存のメモリは保持されます。';

  @override
  String get clearAllMemoriesShowclearallconfirm => 'すべてのメモリを消去しますか？';

  @override
  String deletesAllMemoriesIncludingAiExtractedAnd(int v0) {
    return 'AI が抽出したものと手動で追加したものを含む、全 $v0 件のメモリを削除します。元に戻せません。';
  }

  @override
  String get holdForOneSecondToConfirmClearing => 'すべて消去するには1秒間長押ししてください';

  @override
  String get keepHolding => 'そのまま長押し…';

  @override
  String get holdForSecondToClear => '1秒間長押しして消去';

  @override
  String get closeQuickAsk => 'クイック質問を閉じる';

  @override
  String get quickAsk => 'クイック質問';

  @override
  String get collapseQuickAsk => 'クイック質問を折りたたむ';

  @override
  String get expandQuickAsk => 'クイック質問を展開';

  @override
  String get copiedAsMarkdown => 'Markdown形式でコピーしました';

  @override
  String exported(Object v0) {
    return '$v0を書き出しました';
  }

  @override
  String get shareReport => 'レポートを共有';

  @override
  String get exportMarkdown => 'Markdownを書き出す';

  @override
  String get viewFullCell => '全文を表示';

  @override
  String get copyTextFailed => 'コピーできませんでした。もう一度お試しください。';

  @override
  String get copyFullText => '全文をコピー';

  @override
  String get regenerate => '再生成しますか？';

  @override
  String get rebuildsThisReportUsingTheLatestData =>
      '最新のデータで今期のレポートを作成し、現在の内容を上書きします。';

  @override
  String get regenerateConfirmregenerate => '再生成';

  @override
  String get deleteThisReport => 'このレポートを削除しますか？';

  @override
  String get sourceDataWillBeKept => '元のデータは保持されます。';

  @override
  String get reportDeleted => 'レポートを削除しました';

  @override
  String get countingCompletedTasks => '完了した項目を集計';

  @override
  String get summarizingCategories => 'カテゴリを集計';

  @override
  String get aggregatingData => 'データを集計';

  @override
  String get generateSummary => 'まとめを生成';

  @override
  String get generatingSummary => 'まとめを生成';

  @override
  String get theReportWillContinueInTheBackground =>
      'レポートをバックグラウンドで作成しています。完了時に通知します';

  @override
  String get stopGeneratingConfirmstop => '生成を停止しますか？';

  @override
  String get thePartialDraftWillBeDiscarded => '作成途中の内容は破棄されます。';

  @override
  String get keepGenerating => '生成を続ける';

  @override
  String get stop => '停止';

  @override
  String get markUnread => '未読にする';

  @override
  String get markRead => '既読にする';

  @override
  String get markedUnread => '未読にしました';

  @override
  String get markedRead => '既読にしました';

  @override
  String get generating => '生成中';

  @override
  String get share => '共有';

  @override
  String get aboutSeconds => '目安は10〜30秒';

  @override
  String get thisReportHasBeenDeleted => 'このレポートは削除されました';

  @override
  String dataForWasntAvailableInTimeThis(Object v0) {
    return '$v0のカテゴリデータの取得が間に合わず、取得済みのデータで作成しました';
  }

  @override
  String user(Object v0) {
    return '- ユーザー：$v0';
  }

  @override
  String added(Object v0) {
    return '- 新規：$v0';
  }

  @override
  String completedReportmarkdown(Object v0) {
    return '- 完了：$v0';
  }

  @override
  String completionRate(Object v0) {
    return '- 完了率：$v0';
  }

  @override
  String unfinishedAtPeriodEndIncludingOverdue(Object v0, Object v1) {
    return '- 期末の未完了：$v0件、うち期限超過：$v1件';
  }

  @override
  String tableRecordsIncludingAddedThisPeriod(Object v0, Object v1) {
    return '- テーブルの記録：$v0件、期間内の追加：$v1件';
  }

  @override
  String completedLastPeriod(Object v0) {
    return '- 前期の完了：$v0';
  }

  @override
  String get categories => '## カテゴリ';

  @override
  String get categoryAddedCompleted => '| カテゴリ | 新規 | 完了 |';

  @override
  String get summaryReportmarkdown => '## まとめ';

  @override
  String get noSummaryYet => '（まとめはまだ生成されていません）';

  @override
  String method(Object v0) {
    return '集計基準：$v0';
  }

  @override
  String snapshot(Object v0) {
    return '集計時点：$v0';
  }

  @override
  String monthWeek(Object v0, Object v1, Object v2) {
    return '$v0月第$v1週（$v2）';
  }

  @override
  String formattedValueProductionperiodlabel(Object v0, Object v1) {
    return '$v0年$v1月';
  }

  @override
  String weeklyReportMonthWeek(Object v0, Object v1) {
    return '$v0月第$v1週の週次レポート';
  }

  @override
  String monthlyReportProductionnavtitle(Object v0, Object v1) {
    return '$v0年$v1月の月次レポート';
  }

  @override
  String get customReport => 'カスタムレポート';

  @override
  String get awaitingSummary => 'まとめ待ち';

  @override
  String get summarized => 'まとめ作成済み';

  @override
  String get failed => '失敗';

  @override
  String weeklyReportReportnavtitle(Object v0) {
    return '$v0の週次レポート';
  }

  @override
  String monthlyReportReportnavtitle(Object v0) {
    return '$v0の月次レポート';
  }

  @override
  String get vsLastWeek => '先週比';

  @override
  String get vsLastMonth => '先月比';

  @override
  String get vsLastPeriod => '前期比';

  @override
  String get hourQuotaExhaustedResetsAtTheEnd => '5時間の利用枠を使い切りました。期間終了後に回復します';

  @override
  String get quotaExhaustedForThisPeriodResetsNext =>
      '今期の利用枠を使い切りました。次の期間に回復します';

  @override
  String get reportGenerationFailed => 'レポートを生成できませんでした';

  @override
  String get generateReport => 'レポートを作成';

  @override
  String get searchReports => 'レポートを検索';

  @override
  String get noReportsYet => 'レポートはまだありません';

  @override
  String get noReports => 'レポートはありません';

  @override
  String get noMatchingReports => '一致するレポートはありません';

  @override
  String get generatingBuild => '生成中…';

  @override
  String completedBuild2(Object v0) {
    return '完了 $v0件';
  }

  @override
  String get unread => '。未読';

  @override
  String couldntGenerate(Object v0) {
    return '$v0を作成できませんでした';
  }

  @override
  String get lastWeek => '先週';

  @override
  String get thisMonth => '今月';

  @override
  String get lastMonth => '先月';

  @override
  String weekSubmit(Object v0) {
    return '第$v0週';
  }

  @override
  String get period => '期間';

  @override
  String formattedValueBuild4(Object v0, Object v1) {
    return '$v0月$v1日';
  }

  @override
  String get includedCategories => '対象カテゴリ';

  @override
  String get clearAll => 'すべて消去';

  @override
  String get selectAll => 'すべて選択';

  @override
  String get saveAsDefaultForScheduledReports => '定期レポートの対象範囲として保存';

  @override
  String get weeklyOnMondayAtMonthlyOnThe => '週次は月曜8:00、月次は毎月1日8:00';

  @override
  String get adjustInScheduledReports => '「定期レポート」で変更できます';

  @override
  String get adjustScheduledReports => '定期レポートを設定';

  @override
  String get adjust => '設定を開く ›';

  @override
  String chooseDateBuild3(Object v0) {
    return '日付を選択：$v0';
  }

  @override
  String posterSaved(Object v0) {
    return 'ポスターを保存しました：$v0';
  }

  @override
  String get posterExportFailedTryAgain => 'ポスターを書き出せませんでした。もう一度お試しください';

  @override
  String get markdownCopied => 'Markdownをコピーしました';

  @override
  String get summaryFailedYouCanRetry => 'まとめを生成できませんでした。再試行できます';

  @override
  String get couldntReadReport => 'レポートを読み込めませんでした';

  @override
  String get localSnapshotRetained => 'ローカルのスナップショットは保持されています。';

  @override
  String get reportNotFound => 'レポートが見つかりません';

  @override
  String get tasksCreatedDuringThePeriod => '期間内に作成したタスク';

  @override
  String get unfinishedAtPeriodEnd => '期末の未完了';

  @override
  String get byCategory => 'カテゴリ別の内訳';

  @override
  String get dataRows => 'データ行';

  @override
  String get poster => 'ポスター';

  @override
  String get exportPosterPng => 'ポスターをPNGで書き出す';

  @override
  String get copyMarkdown => 'Markdownをコピー';

  @override
  String completionRateCompletioncard(Object v0) {
    return '完了率 $v0';
  }

  @override
  String get noCategoryRecordsThisPeriod => 'この期間にカテゴリの記録はありません';

  @override
  String createdCompleted(Object v0, Object v1) {
    return '作成$v0件、完了$v1件';
  }

  @override
  String get noPreviousCompletionRate => '前期の完了率なし';

  @override
  String previousPeriod(Object v0) {
    return '$v0（前期';
  }

  @override
  String get noPreviousRecords => '前期の記録なし';

  @override
  String get itemsComparelist => '件';

  @override
  String itemsComparelist2(Object v0) {
    return '$v0件）';
  }

  @override
  String get completionRateBuildpie => '完了率';

  @override
  String totalRows(Object v0) {
    return 'データ行 $v0件';
  }

  @override
  String rowsAddedThisPeriod(Object v0) {
    return '今期の追加 $v0件';
  }

  @override
  String get aiSummary => 'AIによるまとめ';

  @override
  String get summaryFailedSnapshotRetained =>
      'まとめを生成できませんでした。スナップショットは保持されています。';

  @override
  String get reportSummaryDisclosure =>
      '今期と前期の集計値と関連するカテゴリ名を現在のモデルに送信します。タスクと記録の本文は含みません。利用枠を消費する場合があります。';

  @override
  String get retrySummary => 'まとめを再生成';

  @override
  String get reportServiceUnavailable => 'レポートサービスを利用できません';

  @override
  String get generatingReport => 'レポートを生成中';

  @override
  String get generate => '生成';

  @override
  String get generateThisWeeksReport => '今週のレポートを作成';

  @override
  String get generateThisMonthsReport => '今月のレポートを作成';

  @override
  String periodUsesTheTimeZone(Object v0) {
    return '期間は$v0のタイムゾーンで計算します';
  }

  @override
  String completionRateBuild(Object v0) {
    return '完了率 $v0。';
  }

  @override
  String get aiObservationsAndSuggestions => 'AIの所見と提案';

  @override
  String get upcomingTasksBullets => '次期のタスク';

  @override
  String get nextMonthsFocus => '来月の注目点';

  @override
  String get aiGeneratedContent => 'AIが生成した内容';

  @override
  String get aiInsights => 'AIの分析';

  @override
  String weeklyReportPeriodlabel(Object v0, Object v1) {
    return '週次レポート $v0/$v1〜';
  }

  @override
  String sToworkReport(Object v0) {
    return '$v0のToWorkレポート';
  }

  @override
  String methodThisPeriod(Object v0, Object v1, Object v2) {
    return '集計基準：$v0（今回 $v1/$v2）';
  }

  @override
  String get completedByCategory => 'カテゴリ別の完了数';

  @override
  String completedAdded(Object v0, Object v1) {
    return '完了$v0件、新規$v1件';
  }

  @override
  String get summaryBuild => 'まとめ';

  @override
  String get noSummaryYetOpenTheReportTo => 'まとめはまだありません。レポートで作成できます。';

  @override
  String get noPreviousComparison => '前期との比較なし';

  @override
  String addedDonecard(Object v0) {
    return '新規 $v0件';
  }

  @override
  String get needsAttention => '要確認';

  @override
  String get noneOverdue => '期限超過なし';

  @override
  String get newData => '追加されたデータ';

  @override
  String get appearanceSkin => 'スキン';

  @override
  String get appearanceSkinStandard => 'ウォームホワイト（標準）';

  @override
  String get appearanceSkinWinterPlush => '冬のフリース';

  @override
  String get appearanceSkinSummerSurf => '夏の波しぶき';

  @override
  String get appearance => '外観';

  @override
  String get theme => 'テーマ';

  @override
  String get systemDefault => 'システムに合わせる';

  @override
  String get light => 'ライト';

  @override
  String get dark => 'ダーク';

  @override
  String get textSize => '文字サイズ';

  @override
  String get small => '小';

  @override
  String get standard => '標準';

  @override
  String get large => '大';

  @override
  String get newMoon => '新月';

  @override
  String get aGoodTimeToStartAList => '新しいリストを始めるのにぴったりです';

  @override
  String get waxingCrescent => '三日月';

  @override
  String get aGoodTimeToBegin => '始めの一歩にぴったりです';

  @override
  String get firstQuarter => '上弦の月';

  @override
  String get aGoodTimeToWrapUp => '仕上げにぴったりです';

  @override
  String get waxingGibbous => '満ちていく月';

  @override
  String get aGoodTimeForAFinalPush => '追い込みのタイミングです';

  @override
  String get fullMoon => '満月';

  @override
  String get aGoodTimeToCelebrate => '今日はお祝いしましょう';

  @override
  String get waningGibbous => '欠けていく月';

  @override
  String get aGoodTimeToReflect => '振り返りにぴったりです';

  @override
  String get lastQuarter => '下弦の月';

  @override
  String get aGoodTimeToDeclutter => '身の回りを整理してみましょう';

  @override
  String get waningCrescent => '有明の月';

  @override
  String get aGoodTimeForAnEarlyNight => '今夜は早めに休みましょう';

  @override
  String tonight(Object v0, Object v1, Object v2) {
    return '$v0 今夜は$v1。$v2';
  }

  @override
  String get instructionsAdded => '指示を設定済み';

  @override
  String vocabularyWords(Object v0) {
    return 'よく使う単語 $v0件';
  }

  @override
  String get notSetAssistantpreferencessummary => '未設定';

  @override
  String get savedAppliesFromTheNextChat => '保存しました。次の会話から反映されます';

  @override
  String eachTermCanHaveUpToCharacters(Object v0) {
    return '単語は$v0文字以内で入力してください';
  }

  @override
  String isAlreadyInTheList(Object v0) {
    return '「$v0」は登録済みです';
  }

  @override
  String limitTermsRemoveAnUnusedTermFirst(Object v0) {
    return '単語は$v0件までです。不要な単語を削除してください';
  }

  @override
  String get assistantPreferences => 'アシスタントの設定';

  @override
  String get saveInstructions => '指示を保存';

  @override
  String get customInstructions => 'カスタム指示';

  @override
  String get eGReplyInEnglish => '例：日本語で答えてください';

  @override
  String get vocabulary => 'よく使う単語';

  @override
  String get personProjectOrProductName => '人名、プロジェクト名、製品名';

  @override
  String speechVocabulary(Object v0, Object v1) {
    return '音声入力の単語 $v0/$v1';
  }

  @override
  String get whatTheModelReceives => 'モデルに送信する内容';

  @override
  String get eachRequestIncludesTheTimeYourName =>
      '毎回、時刻、呼び名、カスタム指示、登録単語を送信します。エージェントがオンの場合は、カテゴリと進行中のタスク最大12件のタイトルと期限も送信します。';

  @override
  String deleteTerm(Object v0) {
    return '登録単語$v0を削除';
  }

  @override
  String get nameSavedOnThisDevice => 'ユーザー名をこの端末に保存しました';

  @override
  String get useCharactersWithoutLineBreaksOrControl =>
      'ユーザー名は1〜40文字で、改行と制御文字は使用できません';

  @override
  String get profileChangedReloadBeforeSaving =>
      'プロフィールが変更されました。再読み込みしてから保存してください';

  @override
  String get couldntReadOrSaveYourLocalProfile =>
      'プロフィールを読み書きできません。もう一度お試しください';

  @override
  String get profileBuild => 'プロフィール';

  @override
  String get saveName => 'ユーザー名を保存';

  @override
  String get nameBuild => 'ユーザー名';

  @override
  String get enterAName => 'ユーザー名を入力';

  @override
  String get reloadBuild => '再読み込み';

  @override
  String get discardEditsAndReload => '編集を破棄して再読み込み';

  @override
  String get couldntReadLocalSettingsTryAgain => 'ローカル設定を読み込めません。もう一度お試しください';

  @override
  String get quotaUpdated => '利用枠を更新しました';

  @override
  String get thisProviderDoesntOfferAQuotaApi => 'このプロバイダは利用枠の照会に対応していません';

  @override
  String couldntCheckQuota(Object v0) {
    return '利用枠を取得できませんでした：$v0';
  }

  @override
  String get deleteThisAccount => 'このアカウントを削除しますか？';

  @override
  String theSettingsForAndTheKeySaved(Object v0) {
    return '$v0の設定とこの端末に保存したキーを削除します。';
  }

  @override
  String get permanentlyChatHistoryIsRetained => '復元できません。チャット履歴は保持されます。';

  @override
  String get deleteAccount => 'アカウントを削除';

  @override
  String get accountDeleted => 'アカウントを削除しました';

  @override
  String get manualOnly => '手動のみ';

  @override
  String priorityOpenmenu(Object v0, Object v1) {
    return '優先度 $v0$v1';
  }

  @override
  String get useThisAccount => '使用するアカウントに設定';

  @override
  String get turnOffAutomaticFallbackOnSelection => '選択すると自動切り替えがオフになります';

  @override
  String switchedToOpenmenu(Object v0) {
    return '$v0に切り替えました';
  }

  @override
  String get editModelAndKey => 'モデルとキーを編集';

  @override
  String get refreshQuota => '利用枠を更新';

  @override
  String get resumeAccount => '一時停止を解除';

  @override
  String get rejoinAutomaticFallback => '自動切り替えに戻す';

  @override
  String get accountResumed => '一時停止を解除しました';

  @override
  String get excludeFromFallback => '自動切り替えの対象外にする';

  @override
  String get includeInFallback => '自動切り替えの対象にする';

  @override
  String get increasePriority => '優先度を上げる';

  @override
  String get decreasePriority => '優先度を下げる';

  @override
  String get modelsAndUsageBuild => 'モデルと利用枠';

  @override
  String get switchAccountsByPriorityWhenQuotaRuns =>
      '利用枠の不足、速度制限、キーの失効時に、優先順でアカウントを切り替えます。';

  @override
  String get switchAutomaticallyWhenQuotaRunsOut => '利用枠を使い切ったら自動切り替え';

  @override
  String get couldntReadLocalSettings => 'ローカル設定を読み込めません';

  @override
  String get noModelAccountsYet => 'モデルのアカウントはまだありません';

  @override
  String get checkProviderConsole => 'プロバイダの管理画面で確認';

  @override
  String get inUseBuild => '、使用中';

  @override
  String priorityBuild(Object v0, Object v1, Object v2) {
    return '$v0、優先度$v1、$v2';
  }

  @override
  String get inUseBuild2 => '現在使用中';

  @override
  String get connectedUnsaved => '接続しました（未保存）';

  @override
  String get connected => '接続しました';

  @override
  String get serviceRegion => 'サービス地域';

  @override
  String get china => '中国';

  @override
  String get international => 'グローバル';

  @override
  String get chooseProvider => 'プロバイダを選択';

  @override
  String get editModelAccount => 'モデルのアカウントを編集';

  @override
  String get apiEndpoint => 'APIエンドポイント';

  @override
  String get savedLeaveBlankToKeep => '保存済み。空欄で維持';

  @override
  String get enterKey => 'キーを入力';

  @override
  String get cancelTest => 'テストをキャンセル';

  @override
  String get testConnection => '接続をテスト';

  @override
  String get defaultAssistantEnabled => 'デフォルトのアシスタントに設定済み';

  @override
  String get notTheDefaultAssistant => 'デフォルトのアシスタントに未設定';

  @override
  String get quickLaunch => 'クイック起動';

  @override
  String get tryNow => '今すぐ試す';

  @override
  String get quickAskIsUnavailableOnThisDevice => 'この端末ではクイック質問を開けません';

  @override
  String get defaultAssistant => 'デフォルトのアシスタント';

  @override
  String get openQuickAskWithTheAssistantGesture =>
      'アシスタントのジェスチャーでクイック質問を起動できます。電源ボタンの動作はシステムが管理します。';

  @override
  String get setAsDefaultAssistant => 'デフォルトのアシスタントに設定';

  @override
  String get openSystemSettingsAppsDefaultAppsAnd =>
      '設定を開けません。システム設定の「アプリ」→「デフォルトのアプリ」でToWorkを選んでください';

  @override
  String get otherShortcuts => 'その他の起動方法';

  @override
  String get addQuickAskToHomeScreen => 'ホーム画面に「クイック質問」を追加';

  @override
  String get theLauncherDidntAddTheShortcutHold =>
      'ホーム画面に追加できませんでした。ToWorkアイコンを長押しし、「クイック質問」をドラッグしてください';

  @override
  String get addVoiceQuickAskToHomeScreen => 'ホーム画面に「音声で質問」を追加';

  @override
  String get theLauncherDidntAddTheShortcutHoldTheTowork =>
      'ホーム画面に追加できませんでした。ToWorkアイコンを長押しし、「音声で質問」をドラッグしてください';

  @override
  String get systemShortcuts => 'システムのショートカット';

  @override
  String get selectToworkQuickAskOrToworkVoice =>
      'システムメニューで「ToWork クイック質問」または「ToWork 音声で質問」を選びます。';

  @override
  String get huaweiSmartControlDoubleTap => 'HUAWEIスマートキーのダブルタッチ';

  @override
  String get confirmTheSystemPromptThenChooseQuick =>
      '追加を許可したら、スマートキーの「ダブルタッチ」でクイック質問か音声で質問を選びます。';

  @override
  String get controlCenter => 'コントロールセンター';

  @override
  String get editTheQuickSettingsTilesAndAdd => 'クイック設定を編集し、「クイック質問」を追加します。';

  @override
  String get selectTextOrShare => 'テキスト選択または共有';

  @override
  String get chooseAskTowork => '「ToWorkに質問」を選びます。';

  @override
  String get holdTheAppIcon => 'ホーム画面のアイコンを長押し';

  @override
  String get selectQuickAskOrVoiceQuickAsk => '「クイック質問」または「音声で質問」を選びます。';

  @override
  String get morningDigestTime => '朝のダイジェストの時刻';

  @override
  String morningDigestSetTo(Object v0, Object v1) {
    return '朝のダイジェストを$v0:$v1に変更しました';
  }

  @override
  String get memoryPaused => 'メモリを一時停止しました';

  @override
  String get addKey => 'キーを追加';

  @override
  String get accountBuild => 'アカウント';

  @override
  String get accountDetails => 'アカウントの詳細';

  @override
  String get privacyAndPermissions => 'プライバシーと権限';

  @override
  String get aiWritePermissions => 'AIの書き込み権限';

  @override
  String get pauseMemoryBuild => 'メモリを一時停止';

  @override
  String get inputSettings => '入力方法';

  @override
  String get inputAndQuickLaunch => '入力と起動';

  @override
  String get speechDiagnostics => '音声認識の診断';

  @override
  String get defaultInputMethod => 'デフォルトの入力方法';

  @override
  String get voice => '音声';

  @override
  String get keyboard => 'キーボード';

  @override
  String get couldntSaveTryAgainBuild => '保存できませんでした。もう一度お試しください';

  @override
  String get notifications => '通知';

  @override
  String get dueReminders => '期限のリマインダー';

  @override
  String get morningDigest => '朝のダイジェスト';

  @override
  String get off => 'オフ';

  @override
  String get morningDigestSwitch => '朝のダイジェストのオン／オフ';

  @override
  String get reportReadyNotifications => 'レポート完成時に通知';

  @override
  String get notificationSettings => '通知とリマインダーの設定';

  @override
  String get workspaceDataExport => 'ワークスペースのデータを書き出す';

  @override
  String get workspaceDataFiles => 'データの書き出し';

  @override
  String get chooseExportData => '書き出す内容を選択';

  @override
  String get plainJsonExportNotice =>
      '暗号化されていない JSON です。復元には使えません。モデル設定、会話本文、添付ファイルは含みません。';

  @override
  String get exportTasksAndCategories => 'タスク、ステップ、カテゴリ';

  @override
  String get exportTablesAndRows => 'テーブルとすべてのレコード';

  @override
  String get exportReportArchives => 'レポートの集計と要約';

  @override
  String get exportChatTitles => '会話のタイトル';

  @override
  String get exportMemoryContent => '保存済みのメモリ';

  @override
  String get exportJsonFile => 'JSON を書き出す';

  @override
  String get fileSavedExportTimeUnavailable =>
      '書き出しは完了しましたが、最終書き出し日時を更新できませんでした。';

  @override
  String get dataBackup => 'データのバックアップ';

  @override
  String get exportData => 'すべて書き出す';

  @override
  String get lastExport => '前回の書き出し';

  @override
  String get about => 'このアプリについて';

  @override
  String get checkForUpdates => 'アップデートを確認';

  @override
  String get version => 'バージョン';

  @override
  String get openSourceLicenses => 'オープンソースライセンス';

  @override
  String get noMatchingSettings => '一致する設定はありません';

  @override
  String get searchSettings => '設定を検索';

  @override
  String get neverExported => 'まだ書き出していません';

  @override
  String get revokeAiDataConsent => 'AIへのデータ送信の許可を取り消す';

  @override
  String get consentRevoked => '許可を取り消しました';

  @override
  String get privacyPolicy => 'プライバシーポリシー';

  @override
  String get couldntOpen => '開けませんでした';

  @override
  String get thisApiDoesntListModelsEnterA =>
      'このAPIはモデル一覧に対応していません。モデルIDを手入力できます。';

  @override
  String get fetchingModels => 'モデルを取得中';

  @override
  String get noAutomaticModel => '自動で使えるアカウントがありません。モデルを手動で選んでください。';

  @override
  String get selectedModelCannotSeeImages =>
      '現在のモデルは画像に対応していません。画像対応モデルに切り替えて、もう一度お試しください。';

  @override
  String get noAutomaticVisionModel =>
      '自動で使える画像対応モデルがありません。画像対応モデルを手動で選んでください。';

  @override
  String get noAvailableModels => '利用できるモデルはありません';

  @override
  String get noMatchingModels => '一致するモデルはありません';

  @override
  String get searchModels => 'モデルを検索';

  @override
  String get refreshModelList => 'モデル一覧を更新';

  @override
  String get availableModels => '利用可能なモデル';

  @override
  String get customProviderName => 'プロバイダー名';

  @override
  String get providerNameHint => '任意（例：社内サーバー）';

  @override
  String automaticModelIconValue(Object brand) {
    return '自動判別したアイコン、$brand';
  }

  @override
  String manualModelIconValue(Object brand) {
    return '手動で選んだアイコン、$brand';
  }

  @override
  String get genericModelBrand => '汎用';

  @override
  String accountActionValue(Object action, Object account) {
    return '$action、$account';
  }

  @override
  String get modelIcon => 'モデルアイコン';

  @override
  String get changeModelIcon => 'モデルアイコンを変更';

  @override
  String get autoModelIcon => '自動判別';

  @override
  String get resetModelIcon => '自動判別に戻す';

  @override
  String get genericModelIcon => '汎用';

  @override
  String get customModel => 'カスタムモデル';

  @override
  String get model => 'モデル';

  @override
  String get modelId => 'モデルID';

  @override
  String get enterModelId => 'モデルIDを入力';

  @override
  String get fetchModelList => 'モデル一覧を取得';

  @override
  String get selectAFetchedModel => '取得したモデルから選ぶ';

  @override
  String get provider => 'プロバイダ';

  @override
  String get locked => '、未解放';

  @override
  String aiWritePermissionsSetTo(Object v0) {
    return 'AIの書き込み権限を「$v0」に設定しました';
  }

  @override
  String get savingPermissions => '権限を保存中…';

  @override
  String get tableEditsCanBeRevertedInRow => 'テーブルの変更は行の履歴から元に戻せます。';

  @override
  String get checkingSystemStatus => 'システムの状態を確認中…';

  @override
  String get couldntCheckSpeechStatusTryAgain =>
      '音声認識の状態を取得できませんでした。もう一度お試しください。';

  @override
  String get available => '利用可能';

  @override
  String get unavailableBuild2 => '利用不可';

  @override
  String recognitionService(Object v0) {
    return '音声認識サービス：$v0';
  }

  @override
  String get granted => '許可済み';

  @override
  String get partiallyGranted => '一部の権限がありません';

  @override
  String microphoneAndSpeechPermissions(Object v0) {
    return 'マイクと音声認識の権限：$v0';
  }

  @override
  String get supportedWithInstalledLanguageResources => '対応（言語データが必要）';

  @override
  String get supportNotReported => '対応状況は不明です';

  @override
  String onDeviceRecognition(Object v0) {
    return '端末内の音声認識：$v0';
  }

  @override
  String get mandarinLanguageListUnavailable => '対応言語の一覧を取得できません';

  @override
  String systemLanguages(Object v0) {
    return 'システムの言語：$v0';
  }

  @override
  String get checksMandarinRecognitionAndPermissionsWithoutRecording =>
      '選択した言語の音声認識と権限を確認します。録音は行いません。';

  @override
  String get checkAgain => '再診断';

  @override
  String get theTaskForThisReminderNoLonger => 'この通知のタスクは見つかりません';

  @override
  String get todayAt => '今日 18:00';

  @override
  String get tomorrowAt => '明日 09:00';

  @override
  String get nextMondayAt => '次の月曜日 09:00';

  @override
  String get reschedule => '期限を変更';

  @override
  String rescheduledTo(Object v0) {
    return '期限を$v0に変更しました';
  }

  @override
  String get dueDateCleared => '期限を解除しました';

  @override
  String completedTasks(Object v0) {
    return '$v0件を完了しました';
  }

  @override
  String get changeCategory => 'カテゴリを変更';

  @override
  String movedTo(Object v0) {
    return '$v0に移動しました';
  }

  @override
  String get changeDueDate => '期限を変更';

  @override
  String rescheduled(Object v0) {
    return '期限を$v0に変更しました';
  }

  @override
  String deleteTasks(Object v0) {
    return 'タスク$v0件を削除しますか？';
  }

  @override
  String get editOnlySelected => '選択した項目のみ変更';

  @override
  String get confirmSelectedOccurrences =>
      '繰り返しタスクが含まれています。選択した回のみ変更し、他の日付と繰り返しルールは変更しません。';

  @override
  String tooManySelectedTasks(Object v0) {
    return '一度に変更できるのは $v0 件までです。選択を減らしてください。';
  }

  @override
  String get onlySelectedRecurringOccurrencesAreDeletedUndo =>
      '繰り返しタスクは選択した回のみ削除します。10秒以内なら取り消せます。';

  @override
  String deletedTasks(Object v0) {
    return '$v0件を削除しました';
  }

  @override
  String categoryBuild(Object v0) {
    return 'カテゴリ：$v0';
  }

  @override
  String get noTasksMatchTheseFilters => '条件に合うタスクはありません';

  @override
  String get expandCompletedTasks => '完了済みのタスクを展開';

  @override
  String get switchToBoard => 'ボード表示に切り替え';

  @override
  String get switchToList => 'リスト表示に切り替え';

  @override
  String get backToChatHome => 'チャットのホームに戻る';

  @override
  String get list => 'リスト';

  @override
  String get board => 'ボード';

  @override
  String get searchTasks => 'タスクを検索';

  @override
  String selectedBuildselectionbar(Object v0) {
    return '$v0件を選択中';
  }

  @override
  String get deselectAll => 'すべての選択を解除';

  @override
  String itemsBuildgroupheader(Object v0, Object v1) {
    return '$v0、$v1件';
  }

  @override
  String newTaskIn(Object v0) {
    return '「$v0」列に作成';
  }

  @override
  String get noItems => '項目はありません';

  @override
  String get noMatchingTasks => '一致するタスクはありません';

  @override
  String get goToChatBuildempty => 'チャットへ';

  @override
  String get thisListIsEmpty => 'このリストは空です';

  @override
  String get noTasksToday => '今日のタスクはありません';

  @override
  String get nothingScheduledThisWeek => '今週の予定はありません';

  @override
  String get noOverdueTasks => '期限を過ぎたタスクはありません';

  @override
  String get noTasksWithoutADueDate => '期限のないタスクはありません';

  @override
  String get noCompletedTasksYet => '完了したタスクはまだありません';

  @override
  String get listSettings => 'リスト設定';

  @override
  String get groupBy => 'グループ化';

  @override
  String get byCategoryShowmoresheet => 'カテゴリ別';

  @override
  String get byDueDate => '期限別';

  @override
  String get byPriority => '優先度別';

  @override
  String get showCompleted => '完了済みを表示';

  @override
  String get manageCategories => 'カテゴリを管理';

  @override
  String selectedAction(Object v0, Object v1) {
    return '$v0、$v1件選択中';
  }

  @override
  String get someOccurrencesExceedAvailableTimeZoneData =>
      '一部の繰り返しがタイムゾーンデータの範囲外です。終了日を調整してください。既存のタスクは使用できます。';

  @override
  String get someRecurringTasksAreStillPendingExisting =>
      '一部の繰り返しタスクをまだ作成できていません。既存の記録は保持されています。';

  @override
  String recurringTasksGeneratedThrough(
    Object v0,
    Object v1,
    Object v2,
    Object v3,
    Object v4,
  ) {
    return '$v0/$v1/$v2 $v3:$v4までの繰り返しタスクを作成しました';
  }

  @override
  String get recurringTasksWillContinueAfterThisAction =>
      '現在の操作が終わると繰り返しタスクの作成を再開します';

  @override
  String get recurringTasksWillContinueWhenYouReopen =>
      'アプリに戻ると繰り返しタスクの作成を再開します';

  @override
  String get generatingRecurringTasksInBatches => '繰り返しタスクを順次作成中';

  @override
  String get selectedSegment => '、選択済み';

  @override
  String filterByItems(Object v0, Object v1, Object v2) {
    return '$v0で絞り込み、$v1件$v2';
  }

  @override
  String get currentVersion => '現在のバージョン';

  @override
  String get versionHistory => 'バージョン履歴';

  @override
  String get expand => '展開';

  @override
  String get checkingForUpdates => 'アップデートを確認中';

  @override
  String get upToDate => '最新バージョンです';

  @override
  String get updateAvailable => '新しいバージョンがあります';

  @override
  String get downloadingUpdate => 'アップデートをダウンロード中';

  @override
  String get verifyingPatch => 'パッチを検証中';

  @override
  String get verifyingInstaller => 'インストールパッケージを検証中';

  @override
  String get buildingInstaller => 'インストールパッケージを作成中';

  @override
  String get patchReady => 'パッチの準備完了';

  @override
  String get installerReady => 'インストールの準備完了';

  @override
  String get permissionToInstallAppsRequired => 'アプリのインストール許可が必要です';

  @override
  String get confirmInstallationInTheSystemDialog => 'システム画面でインストールを許可してください';

  @override
  String get restartingToApplyUpdate => '再起動してアップデートを読み込み中';

  @override
  String get updateCheckFailed => 'アップデートを確認できませんでした';

  @override
  String get inAppInstallationUnavailableOnThisPlatform =>
      'このプラットフォームはアプリ内インストールに対応していません';

  @override
  String get checkAgainBuild => 'もう一度確認';

  @override
  String get deltaUpdate => '差分アップデート';

  @override
  String get fullInstaller => '完全版パッケージ';

  @override
  String get whatsNew => '今回のアップデート';

  @override
  String get deltaUpdateIncompleteSwitchedToTheFull =>
      '差分アップデートを完了できなかったため、完全版に切り替えました。';

  @override
  String get allowThisSourceThenReturnToInstall =>
      'この提供元を許可してから、インストールに戻ってください。';

  @override
  String get restoreAndRestart => '復元して再起動';

  @override
  String get updateAndRestart => '更新して再起動';

  @override
  String get downloadUpdate => 'アップデートをダウンロード';

  @override
  String get cancelUpdate => 'アップデートをキャンセル';

  @override
  String get pauseDownload => 'ダウンロードを一時停止';

  @override
  String get restartNow => '今すぐ再起動';

  @override
  String get installAndReopen => 'インストールして開く';

  @override
  String get reopenInstaller => 'インストール画面を開く';

  @override
  String get filterCategories => 'カテゴリで絞り込み';

  @override
  String get askAi => 'AIに質問';

  @override
  String get scheduleOverview => '予定の可視化';

  @override
  String get switchScheduleView => '予定の表示を切り替え';

  @override
  String get createTaskOnSelectedDate => '選択した日にタスクを作成';

  @override
  String get searchSchedule => '予定を検索';

  @override
  String get heatmap => 'ヒートマップ';

  @override
  String get calendar => 'カレンダー';

  @override
  String get distribution => '内訳';

  @override
  String get trends => '推移';

  @override
  String get tasksCompleted => '完了したタスク数';

  @override
  String get itemsVizStats => '件';

  @override
  String get tasksAdded => '追加したタスク数';

  @override
  String get recordsAdded => '追加した記録数';

  @override
  String get rowsVizStats => '件';

  @override
  String formattedValueOpenday(Object v0, Object v1, Object v2) {
    return '$v0月$v1日（$v2）';
  }

  @override
  String alreadyHighPriorityItemsThatDay(Object v0) {
    return 'この日の優先度の高いタスクは$v0件です';
  }

  @override
  String movedToReschedule(Object v0, Object v1, Object v2) {
    return '$v0月$v1日に変更しました$v2';
  }

  @override
  String get previousMonthBuild => '前月';

  @override
  String get nextMonthBuild => '翌月';

  @override
  String get noTasksThisMonth => '今月のタスクはありません';

  @override
  String get todayBuild => '今日、';

  @override
  String get overdueItems => '、期限超過あり';

  @override
  String tasksBuild2(Object v0, Object v1, Object v2, Object v3, Object v4) {
    return '$v0月$v1日、$v2タスク$v3件$v4';
  }

  @override
  String get pieChart => '円グラフ';

  @override
  String get barChart => '棒グラフ';

  @override
  String get switchChart => 'グラフを切り替え';

  @override
  String get addCategoriesToYourTasksToSee => '内訳を表示するには、タスクを複数のカテゴリに分類してください。';

  @override
  String get organizeCategories => 'カテゴリを整理';

  @override
  String completeBuildpie(Object v0, Object v1) {
    return '$v0 完了率$v1%';
  }

  @override
  String itemsComplete(Object v0, Object v1, Object v2) {
    return '$v0、$v1件、完了率$v2%';
  }

  @override
  String itemsCompleteBuildpie(Object v0, Object v1) {
    return '$v0件、完了率$v1%';
  }

  @override
  String get metric => '集計基準';

  @override
  String scale(Object v0) {
    return '色の濃さ：$v0';
  }

  @override
  String get activity => '活動状況';

  @override
  String daysRecorded(Object v0) {
    return '記録した日数 $v0日';
  }

  @override
  String changeMetricCurrently(Object v0) {
    return '集計基準を切り替え、現在：$v0';
  }

  @override
  String get activityByDay => '日別で見る';

  @override
  String get activityItemUnit => '件';

  @override
  String get activityRowUnit => '件';

  @override
  String activityHeatmapForPastYear(Object v0, Object v1, Object v2) {
    return '活動ヒートマップ、$v0。直近52週で$v1$v2。';
  }

  @override
  String get less => '少';

  @override
  String get moreBuild => '多';

  @override
  String yearBuild(Object v0, Object v1) {
    return '直近52週 $v0$v1';
  }

  @override
  String get tablesTablename => 'テーブル';

  @override
  String rowsAdded(Object v0, Object v1) {
    return '$v0の新規データ $v1件';
  }

  @override
  String get noActivityThisDay => 'この日の記録はありません。';

  @override
  String formattedValueBuild5(Object v0, Object v1, Object v2) {
    return '$v0月$v1日（$v2）';
  }

  @override
  String get noMatchingTasksBuild => '一致するタスクはありません';

  @override
  String get noTasksOnThisDay => 'この日のタスクはありません';

  @override
  String get createdVsCompleted => '作成数と完了数';

  @override
  String weeks(Object v0) {
    return '$v0週間';
  }

  @override
  String get changePeriod => '集計期間を切り替え';

  @override
  String get trendsAppearAfterTwoWeeksOfActivity => '2 週間分の記録がそろうと傾向を表示します。';

  @override
  String thisWeekCreatedCompleted(Object v0, Object v1) {
    return '今週は$v0件作成、$v1件完了';
  }

  @override
  String lastWeeksCreatedCompleted(Object v0, Object v1, Object v2) {
    return '直近$v0週間で$v1件作成、$v2件完了';
  }

  @override
  String trendCompletion(Object v0, Object v1, Object v2) {
    return '期限到来分の完了率 $v0%（$v1/$v2）';
  }

  @override
  String get trendCompletionBasis =>
      '期間中に期限を迎えたタスクのうち、期末までに完了した割合です。期末前に取り消したものは除きます。';

  @override
  String get trendNoRate => '期限到来分の完了率 — 対象のタスクなし';

  @override
  String get trendNoPrevious => '前期は比較対象がありません';

  @override
  String trendIncrease(num v0) {
    return '前期比 $v0 ポイント上昇';
  }

  @override
  String trendDecrease(num v0) {
    return '前期比 $v0 ポイント低下';
  }

  @override
  String get trendUnchanged => '前期と同じ';

  @override
  String weekCreatedCompleted(Object v0, Object v1, Object v2) {
    return '第$v0週：作成$v1件、完了$v2件';
  }

  @override
  String get noDueTime => '期限なし';

  @override
  String dueAt(Object v0, Object v1) {
    return '$v0:$v1まで';
  }

  @override
  String markIncompleteBuild(Object v0) {
    return '完了を取り消す：$v0';
  }

  @override
  String completeBuild2(Object v0) {
    return '完了：$v0';
  }

  @override
  String get noFiltersShowingAll => 'すべて表示中';

  @override
  String filteredByChartsUpdated(Object v0) {
    return '絞り込み：$v0。グラフを更新しました';
  }

  @override
  String get selectedDoubleTapToClear => '選択済み、ダブルタップで解除';

  @override
  String filterBuild(Object v0, Object v1) {
    return '絞り込み：$v0、$v1';
  }

  @override
  String get closeModelAccount => 'モデルアカウントを閉じる';

  @override
  String get toworkQuickAsk => 'ToWork クイック質問';

  @override
  String get generatingInBackground => 'バックグラウンドで生成中';

  @override
  String get newChatHeader => '新しいチャット';

  @override
  String get openInTowork => 'ToWorkで開く';

  @override
  String get whatsLeftToday => '今日の残りのタスク';

  @override
  String get whatElseDoINeedToDo => '今日のタスクは何が残っていますか？';

  @override
  String get addATask => 'タスクを記録';

  @override
  String get helpMeAddATask => 'タスクを追加してください：';

  @override
  String get whatDidIDoThisWeek => '今週の振り返り';

  @override
  String get summarizeWhatICompletedThisWeek => '今週完了したことをまとめてください';

  @override
  String get saveAsTask => 'タスクとして記録';

  @override
  String turnThisIntoATask(Object v0) {
    return '以下の内容をタスクとして記録してください：\n$v0';
  }

  @override
  String get summarize => '要点をまとめる';

  @override
  String summarizeTheseKeyPoints(Object v0) {
    return '以下の内容の要点をまとめてください：\n$v0';
  }

  @override
  String get workWithThisText => 'このテキストを使う';

  @override
  String get couldntOpenTheWorkspaceYourDataIs =>
      'ワークスペースを開けません。既存のデータは保持されています。';

  @override
  String get closeProfile => 'プロフィールを閉じる';

  @override
  String get pageNotFound => 'ページが見つかりません';

  @override
  String get thisPageMayHaveMovedOrBeen => 'このページは移動または削除された可能性があります';

  @override
  String get backToHome => 'ホームに戻る';

  @override
  String toworkAvailable(Object v0) {
    return 'ToWork $v0にアップデートできます';
  }

  @override
  String get restoreBaseVersionAvailable => 'ベースバージョンに戻せます';

  @override
  String patchPAvailable(Object v0) {
    return 'パッチ P$v0にアップデートできます';
  }

  @override
  String viewUpdate(Object v0) {
    return '$v0、アップデートを表示';
  }

  @override
  String get viewUpdateBuild => 'アップデートを表示';

  @override
  String get remindMeLater => 'あとで通知';

  @override
  String get expandSidebar => 'サイドバーを開く';

  @override
  String get languageLabel => '言語';

  @override
  String get english => 'English';

  @override
  String get weekdaySunday => '日';

  @override
  String windowHours(int v0) {
    return '$v0時間';
  }

  @override
  String windowDays(int v0) {
    return '$v0日';
  }

  @override
  String windowMinutes(int v0) {
    return '$v0分';
  }

  @override
  String get defaultNickname => 'ローカルユーザー';

  @override
  String chooseNamedTask(String title) {
    return 'どの「$title」ですか？';
  }

  @override
  String undoneChoice(Object choice) {
    return '取り消し済み　$choice';
  }

  @override
  String skippedMissingChoice(Object choice) {
    return '対象が見つからないためスキップしました　$choice';
  }

  @override
  String confirmedChoice(String choice) {
    return '$choiceを承認しました';
  }

  @override
  String rejectedChoice(String choice) {
    return '$choiceを却下しました';
  }

  @override
  String get reselectRecord => '選び直す';

  @override
  String get recordCandidateRemoved => '一部のタスクは削除されました。';

  @override
  String get noneOfTheseRecords => 'どれでもない';

  @override
  String get recordQueryUnavailable => '記録またはフィールドを利用できません';

  @override
  String resultRecordCount(int count) {
    return '$count件';
  }

  @override
  String changeRecordField(String field, String value, String title) {
    return '「$title」の$fieldを$valueに変更します。';
  }

  @override
  String markRecordField(String field, String value) {
    return '$field → $value';
  }

  @override
  String viewChatGeneratedBy(String model) {
    return '元のチャットを表示（$modelで生成）';
  }

  @override
  String get localErrorLog => 'ローカルエラーログ';

  @override
  String get localErrorLogScopeNotice =>
      'ログは端末内にのみ保存され、自動送信やバックアップの対象外です。時刻、バージョン、起動元、エラーの種類と匿名化したスタックのみを記録します。キー、エラー本文、パス、録音、文字起こし、タスク、メモリは含みません。';

  @override
  String localErrorLogSummary(int count, String usedKb, String limitKb) {
    return '$count 件、$usedKb / $limitKb KB';
  }

  @override
  String get localErrorLogEmpty => 'ローカルエラー記録はありません。';

  @override
  String get localErrorLogLoadFailed => 'ローカルエラーログを読み込めませんでした。もう一度お試しください。';

  @override
  String get localErrorLogDegradedNotice =>
      'ストレージエラーのため記録を停止しました。保存済みのログは表示、書き出しができます。';

  @override
  String get localErrorLogExport => 'ログをエクスポート';

  @override
  String get localErrorLogClear => 'ログを消去';

  @override
  String get localErrorLogClearTitle => 'ローカルエラーログを消去しますか？';

  @override
  String get localErrorLogClearMessage => 'この端末に保存されているすべてのエラー記録が削除され、元に戻せません。';

  @override
  String get localErrorLogCleared => 'ローカルエラーログを消去しました';

  @override
  String get localErrorLogClearFailed => 'ローカルエラーログの消去に失敗しました。もう一度お試しください';

  @override
  String get localErrorLogEntryMain => 'メインアプリ';

  @override
  String get localErrorLogEntryQuickAssist => 'クイック質問';

  @override
  String get localErrorLogSourceFramework => 'フレームワーク';

  @override
  String get localErrorLogSourceAsync => '非同期';

  @override
  String get localErrorLogSourceStartup => '起動時';

  @override
  String get localErrorLogRetry => '再試行';

  @override
  String get reportDeviceTimezone => '新しいレポートには端末のタイムゾーンを使います。';

  @override
  String get reportTimezoneUnavailable => '端末のタイムゾーンを確認し、もう一度お試しください。';

  @override
  String get reportDueRate => '期限到来分の完了率';

  @override
  String get reportCarried => '期末の繰越';

  @override
  String get reportLegacyBasis => '旧集計 v1';

  @override
  String reportMissingHistory(int count) {
    return '取消日時が不明な $count 件は取消済みとして集計しています。';
  }

  @override
  String get reportDifferentBasis => '集計方法が異なるため比較できません。';

  @override
  String reportRateChange(String change, int previous) {
    return '$change ポイント（前期 $previous%）';
  }

  @override
  String reportCountChange(String change, int previous) {
    return '$change 件（前期 $previous 件）';
  }

  @override
  String reportRateLine(String name, String value, String fraction) {
    return '- $name $value（$fraction）';
  }

  @override
  String reportEndCounts(int open, int carried) {
    return '- 期末の未完了 $open 件、うち繰越 $carried 件';
  }

  @override
  String get reportNewTaskBasis => '繰り返しタスクは期限日で集計します。';

  @override
  String get reportCarryBasis => '期限を過ぎて期末も未完了のタスク';

  @override
  String reportOverview(
    String title,
    String range,
    String status,
    String rate,
    int done,
    int created,
    String carry,
    int count,
  ) {
    return '$title、$range、$status、$rate、完了 $done 件、新規 $created 件、$carry $count 件';
  }

  @override
  String get voiceInputFailedRetry => '音声入力に失敗しました。もう一度お試しください。';

  @override
  String get reportNoRate => '比較できる完了率がありません';

  @override
  String get voiceInterruptedDraft => '録音が中断されました。文字は入力欄に残っています。';

  @override
  String get reportChooseMonth => '月を選択';

  @override
  String reportChooseYear(int year) {
    return '$year年';
  }

  @override
  String get reportPreviousYear => '前年';

  @override
  String get reportNextYear => '翌年';

  @override
  String get reportFinalized => '確定済み';

  @override
  String get reportDraftState => '集計中';

  @override
  String reportRevisionNumber(int revision) {
    return '第$revision版';
  }

  @override
  String get reportRevise => '新版を作成';

  @override
  String get reportReviseQuestion => '新しい版を作成しますか？';

  @override
  String get reportRevisionNotice =>
      '最新のデータで再集計します。旧版は引き続き閲覧できます。AI によるまとめは別途生成します。';

  @override
  String get reportVersionHistory => '版を切り替え';

  @override
  String get reportSummaryStale => '以前のまとめ';

  @override
  String get reportSummaryStaleBody => '更新前の集計に基づく要約です。最新のデータで再作成できます。';

  @override
  String get reportCurrentVersion => '最新版';

  @override
  String get reportOldVersion => '旧版';

  @override
  String get reportWeekBreakdown => '週別集計';

  @override
  String reportWeekFigures(int created, int done) {
    return '追加 $created 件、完了 $done 件';
  }

  @override
  String get reportMonthlyRoutines => '毎月の定例タスク';

  @override
  String get reportNoRoutines => '今月が期限の定例タスクはありません。';

  @override
  String get reportCarryList => '繰り越しタスク';

  @override
  String get reportCarryNotice => '選択したタスクだけを変更します。確定した数値は変わりません。';

  @override
  String get reportMoveDue => '延期';

  @override
  String get reportDropTask => '取りやめる';

  @override
  String get reportDropQuestion => 'このタスクを取りやめますか？';

  @override
  String reportDropNotice(String name) {
    return '「$name」はキャンセル済みとして残ります。';
  }

  @override
  String get reportCarryChanged => 'タスクが変更されました。更新してからやり直してください。';

  @override
  String get reportNotPending => '対応済みです';

  @override
  String get reportCarriedUpdated => 'タスクを更新しました';

  @override
  String get reportRevisionConflict => 'レポートが変更されました。更新してからやり直してください。';

  @override
  String get reportOutput => 'レポートを書き出す';

  @override
  String get reportArchiveReadOnly => 'この期間の旧アーカイブ';

  @override
  String get workspaceBackupTitle => 'バックアップと復元';

  @override
  String get workspaceBackupLoadFailed => 'バックアップの状態を読み込めませんでした。再試行してください。';

  @override
  String get workspaceBackupLastBackup => '前回のバックアップ';

  @override
  String get workspaceBackupNever => '未バックアップ';

  @override
  String get workspaceBackupReminderSwitch => 'バックアップのリマインダー';

  @override
  String get workspaceBackupReminderHint =>
      '前回のバックアップから14日後にここでお知らせします。自動アップロードはありません。';

  @override
  String get workspaceBackupReminderDueNever =>
      '機種変更や再インストールの前に、完全なバックアップを保存してください。';

  @override
  String workspaceBackupReminderDueDays(int days) {
    return '前回のバックアップから$days日以上経過しました。新しいバックアップを保存してください。';
  }

  @override
  String get workspaceBackupReminderSaveFailed =>
      'バックアップ通知の設定を更新できませんでした。再試行してください。';

  @override
  String get workspaceBackupCreateHeading => '完全バックアップを作成';

  @override
  String get workspaceBackupBaseScopeNotice =>
      'タスク、カテゴリ、繰り返し、表、レポート、関連する添付ファイルを含みます。';

  @override
  String get workspaceBackupIncludeChats => '会話全文と会話の添付ファイルを含める';

  @override
  String get workspaceBackupIncludeMemories => '保存済みのメモリを含める';

  @override
  String get workspaceBackupExclusionNotice =>
      'バックアップは暗号化されません。安全に保管してください。モデルのキー、エラーログ、通知ID、実行待ちのAI提案は含みません。';

  @override
  String get workspaceBackupSystemBoundaryNotice =>
      '機種変更には完全なバックアップをお使いください。JSONでは復元できません。システムのバックアップには一部のデータが含まれない場合があります。';

  @override
  String get workspaceBackupCreateAction => 'バックアップを作成';

  @override
  String get workspaceBackupSaved => 'バックアップを保存しました';

  @override
  String get workspaceBackupRestoreHeading => 'バックアップから復元';

  @override
  String get workspaceBackupRestoreIntro => '内容を検証してプレビューし、確認後に復元します。';

  @override
  String get workspaceBackupSelectAction => 'バックアップファイルを選択';

  @override
  String get workspaceBackupRecoveryPointHeading => '最新の自動復元ポイント';

  @override
  String get workspaceBackupRecoveryPointHint =>
      '前回の置き換え前にこの端末に保存しました。復元前に内容を確認できます。';

  @override
  String get workspaceBackupRecoveryPointAction => 'この復元ポイントをプレビュー';

  @override
  String get workspaceBackupStagePreparingExport => 'データと添付ファイルを読み込み中…';

  @override
  String get workspaceBackupStageVerifyingExport => 'バックアップを検証中…';

  @override
  String get workspaceBackupStageSavingExport => '保存先の選択を待っています…';

  @override
  String get workspaceBackupStageSelected => 'バックアップを選択しました';

  @override
  String get workspaceBackupStageValidating => 'ファイルとレコードを検証中…';

  @override
  String get workspaceBackupStageStaging => '復元する内容を確認中…';

  @override
  String get workspaceBackupStageCommitting => 'ワークスペースを切り替え中…';

  @override
  String get workspaceBackupPreviewHeading => '復元内容の確認';

  @override
  String get workspaceBackupSourceFileLabel => 'バックアップファイル';

  @override
  String get workspaceBackupSourceRecoveryPointLabel => '端末内の自動復元ポイント';

  @override
  String get workspaceBackupUnencryptedBadge => '暗号化なし';

  @override
  String get workspaceBackupEncryptedBadge => '暗号化済み';

  @override
  String workspaceBackupMetaVersion(String appVersion, int schemaVersion) {
    return 'アプリ $appVersion（スキーマ $schemaVersion）';
  }

  @override
  String get workspaceBackupSourceIdentityLabel => 'バックアップのユーザー';

  @override
  String get workspaceBackupTargetIdentityLabel => '現在のユーザー';

  @override
  String workspaceBackupIdentityValue(String nickname, String userId) {
    return '$nickname（$userId）';
  }

  @override
  String get workspaceBackupDifferentIdentityNotice =>
      '復元後はバックアップのユーザーに切り替わります。';

  @override
  String get workspaceBackupScopeBothIncluded => '業務データ、会話、メモリ、関連する添付ファイルを含みます';

  @override
  String get workspaceBackupScopeChatsOnly =>
      '業務データ、会話、関連する添付ファイルを含みます。メモリは含みません。';

  @override
  String get workspaceBackupScopeMemoriesOnly =>
      '業務データ、メモリ、関連する添付ファイルを含みます。会話は含みません。';

  @override
  String get workspaceBackupScopeCoreOnly =>
      '業務データと関連する添付ファイルのみです。会話とメモリは含みません。';

  @override
  String workspaceBackupCountTodos(int count) {
    return 'タスク $count';
  }

  @override
  String workspaceBackupCountCategories(int count) {
    return 'カテゴリ $count';
  }

  @override
  String workspaceBackupCountSeries(int count) {
    return '繰り返し $count';
  }

  @override
  String workspaceBackupCountTables(int count) {
    return 'データ表 $count';
  }

  @override
  String workspaceBackupCountRows(int count) {
    return 'レコード $count';
  }

  @override
  String workspaceBackupCountReports(int count) {
    return 'レポート $count';
  }

  @override
  String workspaceBackupCountChats(int count) {
    return '会話 $count';
  }

  @override
  String workspaceBackupCountMemories(int count) {
    return 'メモリ $count';
  }

  @override
  String workspaceBackupCountAttachments(int count) {
    return '添付 $count';
  }

  @override
  String get workspaceBackupEmptyTargetNotice => '現在のワークスペースは空です。そのまま取り込めます。';

  @override
  String workspaceBackupReplaceWarning(int count) {
    return '現在のワークスペースの$count件をすべて置き換えます。統合はできません。先にこの端末に復元ポイントを保存し、検証します。';
  }

  @override
  String get workspaceBackupReplaceAcknowledge => 'ワークスペース全体の置き換えに同意します';

  @override
  String get workspaceBackupPostRestoreBoundary =>
      '復元後はモデルのキーを再設定してください。未完了の会話や提案は自動実行されません。通知は端末の権限に従って再登録され、配信はシステムが管理します。';

  @override
  String get workspaceBackupConfirmImportAction => '現在のワークスペースに取り込む';

  @override
  String get workspaceBackupConfirmReplaceAction => '置き換えて復元';

  @override
  String get workspaceBackupRevalidateAction => '再度確認';

  @override
  String get workspaceBackupCompletedHeading => 'ワークスペースを復元しました';

  @override
  String workspaceBackupCompletedSummary(int count) {
    return '$count件を復元しました。AIを使う前に「モデルと使用量」でキーを再設定してください。';
  }

  @override
  String get workspaceBackupCompletedRecoverySaved =>
      '元のワークスペースをこの端末の復元ポイントに保存しました。';

  @override
  String get workspaceBackupDoneAction => '完了';

  @override
  String get workspaceBackupErrUnsupportedVersion =>
      'このバックアップのバージョンには対応していません。ToWorkを更新してください。';

  @override
  String get workspaceBackupErrSizeLimit =>
      'サイズまたはファイル数が上限を超えました。別のバックアップを選択してください。';

  @override
  String get workspaceBackupErrInvalidPath =>
      '無効なパスまたはリンクがあります。元のバックアップを選択してください。';

  @override
  String get workspaceBackupErrChecksum => '検証に失敗しました。破損していないバックアップを選択してください。';

  @override
  String get workspaceBackupErrMissingAttachment =>
      '添付ファイルが不足しています。完全なバックアップを選択してください。';

  @override
  String get workspaceBackupErrInvalidReference =>
      'レコードまたは関連付けが無効です。別のバックアップを選択してください。';

  @override
  String get workspaceBackupErrInvalidFormat =>
      'バックアップを認識できません。完全なバックアップのZIPファイルを選択してください。';

  @override
  String get workspaceBackupErrBusy =>
      'ワークスペースは使用中です。クイックアシストを閉じるか、処理の終了後に再試行してください。';

  @override
  String get workspaceBackupErrStorage => '読み書きに失敗しました。空き容量と権限を確認してください。';

  @override
  String get workspaceBackupErrChanged => 'ワークスペースまたはバックアップが変わりました。再度確認してください。';

  @override
  String get workspaceBackupErrUnknown =>
      '処理に失敗しました。ワークスペースは変更されていません。再試行してください。';

  @override
  String get exportPdf => 'PDFを書き出す';

  @override
  String get exportPdfSaved => 'PDFを保存しました';

  @override
  String get pdfExportFailedTryAgain => 'PDFを書き出せませんでした。もう一度お試しください';

  @override
  String get reportSummaryOutdatedNote => '更新前の集計に基づく要約です。';

  @override
  String get reportSummaryEmpty => 'まとめなし';

  @override
  String get reportRoutineCompletedColumn => '達成';

  @override
  String get reportMetricsDigest => '集計ダイジェスト';

  @override
  String get reportCarryFailed => 'タスクを更新できませんでした。再試行してください。';

  @override
  String get workspaceBackupAlreadyRestored =>
      'このバックアップは取り込み済みです。現在のワークスペースは変更されていません。';

  @override
  String get workspaceBackupPointUnavailable =>
      '復元ポイントを検証できません。新しいバックアップの作成や別のファイルの選択は可能です。';

  @override
  String get workspaceBackupDueLabel => 'バックアップ推奨';

  @override
  String get workspaceBackupSettingsReplaceWarning =>
      '現在のワークスペースと設定を置き換えます。統合はできません。先にこの端末に復元ポイントを保存し、検証します。';

  @override
  String get todoHistoryTitle => 'タスク履歴';

  @override
  String get todoHistoryEmpty => '完了またはキャンセルしたタスクはありません';

  @override
  String get todoHistoryUpdated => '履歴が変更されました。再読み込みしてください。';

  @override
  String get todoHistoryLoadFailed => 'タスク履歴を読み込めませんでした';

  @override
  String get todoHistoryAllTime => 'すべての日付';

  @override
  String get workspaceBackupIncludeCaptures => '保存済みのクイックメモの原文を含める';

  @override
  String get workspaceBackupContainsCaptures => '原文を含みます。録音と下書きは対象外です。';

  @override
  String get workspaceBackupNoCaptures => 'クイックメモの原文は含みません';

  @override
  String get recallExpired => '参照元が変更されたか、利用できません';

  @override
  String get recallReadFailed => '読み込めません。タップして再試行';

  @override
  String get recallClarify => '過去の記録を調べますか？ リマインダーの設定や記憶の保存もできます。';

  @override
  String recallDoneOn(String date) {
    return '$dateに完了';
  }

  @override
  String get recallConfirmed => '確認済みの記憶';

  @override
  String recallPeriod(String month, int count) {
    return '$monthに$count件完了';
  }

  @override
  String get recallLocal => '端末内のキーワード検索';

  @override
  String get recallEmpty => '該当する記録はありません';

  @override
  String get routineOrdinalFirst => '第1';

  @override
  String get routineOrdinalSecond => '第2';

  @override
  String get routineOrdinalThird => '第3';

  @override
  String get routineOrdinalFourth => '第4';

  @override
  String get routineOrdinalLast => '最終';

  @override
  String get routineSummaryMonthEnd => '月末';

  @override
  String get routineSummaryLastWorkday => '最終営業日';

  @override
  String routineSummaryNthWeekday(String ordinal, String weekday) {
    return '$ordinal$weekday';
  }

  @override
  String get quickCaptureAction => 'クイック記録';

  @override
  String get quickCaptureVoiceAction => '長押しで記録';

  @override
  String get quickCaptureSheetTitle => 'オフライン記録';

  @override
  String get quickCaptureOfflineDisclosure => '端末に保存します。モデルの利用枠は使いません。';

  @override
  String get quickCaptureListeningHint => '指を離すと記録します';

  @override
  String get quickCaptureTapToSpeak => 'タップして音声で記録';

  @override
  String get quickCaptureTextHint => '明日午後3時に会議';

  @override
  String get quickCaptureSaveAction => '記録する';

  @override
  String get quickCaptureStopAndSave => '完了して記録';

  @override
  String get quickCaptureEditDraft => '下書きにする';

  @override
  String get quickCaptureUseTextInstead => '文字入力に切り替え';

  @override
  String get quickCapturePreviewHeading => '認識中（未保存）';

  @override
  String get quickCaptureDraftPreviewHeading => '未保存の下書き';

  @override
  String get quickCaptureInterruptedDraftNotice => '録音が中断されたため、下書きに残しました。';

  @override
  String get quickCaptureSaveFailedDraftRetained =>
      '保存できませんでした。下書きを残しました。再試行してください。';

  @override
  String get quickCaptureSavedSingle => '記録しました';

  @override
  String quickCaptureSavedCount(int count) {
    return '$count 件を記録しました';
  }

  @override
  String get quickCaptureUndoneNotice => '今回の記録を取り消しました';

  @override
  String get quickCaptureNeedsReview => '要整理';

  @override
  String get quickCaptureRecurringBadge => '繰り返し';

  @override
  String get quickCaptureReminderBadge => 'リマインダーあり';

  @override
  String quickCaptureClarifyPrompt(String title) {
    return '「$title」の時刻を確認';
  }

  @override
  String quickCaptureClarifyMorning(String time) {
    return '午前 $time';
  }

  @override
  String quickCaptureClarifyAfternoon(String time) {
    return '午後 $time';
  }

  @override
  String quickCaptureClarifyEvening(String time) {
    return '夜 $time';
  }

  @override
  String get quickCaptureClarifyKeepReview => '後で整理';

  @override
  String get quickCaptureEditTask => '編集';

  @override
  String get quickCaptureNewAnother => '続けて記録';

  @override
  String get quickCaptureRefineOptional => 'モデルで調整（利用枠を使う場合があります）';

  @override
  String get quickCaptureSourceHeading => 'オフライン記録から作成';

  @override
  String get quickCaptureSourceQuickAsk => 'クイック質問の音声記録';

  @override
  String get quickCaptureSourceTile => 'クイック記録タイル';

  @override
  String get quickCaptureSourceTodoVoice => 'タスク画面の長押し音声';

  @override
  String get quickCaptureSourceText => '文字のクイック記録';

  @override
  String get quickCaptureSourceSystemShortcut => 'システム音声ショートカット';

  @override
  String get quickCaptureMarkReviewed => '整理済みにする';

  @override
  String get quickCaptureRawTranscriptLabel => '原文';

  @override
  String get quickCaptureClearTranscriptAction => '元の発話を消去';

  @override
  String get quickCaptureClearTranscriptTitle => '原文を消去しますか？';

  @override
  String get quickCaptureClearTranscriptMessage => '原文は元に戻せません。タスクは残ります。';

  @override
  String get quickCaptureTranscriptCleared => '元の発話は消去されました';

  @override
  String get quickCaptureMetricsTitle => 'クイック記録の統計';

  @override
  String get quickCaptureMetricsScopeNotice => '端末内でのみ集計します。原文は含めず、送信もしません。';

  @override
  String get quickCaptureMetricsDenominatorNote =>
      '再試行はまとめて1回と数えます。取り消し率の分母は保存できた回数です。';

  @override
  String get quickCaptureMetricsOverall => 'すべての記録入口';

  @override
  String quickCaptureMetricsFirstPass(int succeeded, int total) {
    return '初回成功 $succeeded/$total';
  }

  @override
  String quickCaptureMetricsUndoRate(int undone, int committed) {
    return '取り消し $undone/$committed';
  }

  @override
  String quickCaptureMetricsLatency(int median, int avg) {
    return '保存時間の中央値 $median ミリ秒、平均 $avg ミリ秒';
  }

  @override
  String get quickCaptureMetricsLatencyEmpty => '保存時間の記録はありません';

  @override
  String quickCaptureMetricsCancelledAndInterrupted(
    int cancelled,
    int interrupted,
  ) {
    return 'キャンセル $cancelled 回、システム中断 $interrupted 回';
  }

  @override
  String get quickCaptureMetricsEmpty => 'クイック記録の集計データはまだありません。';

  @override
  String get quickCaptureFailureNoResult => '音声を認識できませんでした';

  @override
  String get quickCaptureFailurePermission => 'マイクまたは音声認識の権限がありません';

  @override
  String get quickCaptureFailureRecognizer => '認識エンジンを利用できません';

  @override
  String get quickCaptureFailureTimeout => '認識がタイムアウトしました';

  @override
  String get quickCaptureFailureTooLong => '文字数の上限を超えました';

  @override
  String get quickCaptureFailureStorage => '端末ストレージへの書き込みに失敗';

  @override
  String get quickCaptureFailureConflict => 'タスクが変更されました';

  @override
  String quickCaptureFailureCountItem(String reason, int count) {
    return '$reason $count 回';
  }

  @override
  String get routineModeSpecificDay => '指定日';

  @override
  String get routineModeMonthEnd => '月末';

  @override
  String get routineModeLastWorkday => '最終営業日';

  @override
  String get routineModeNthWeekday => '第何曜日';

  @override
  String get routineWorkdayFallbackNotice => '祝日情報のない年は月曜から金曜で計算します。';

  @override
  String get routineNextThreeDates => '次回から3回';

  @override
  String routineEntryCount(int count) {
    return '毎月の定例タスク $count件';
  }

  @override
  String get routineManageAction => '毎月の定例タスクを管理';

  @override
  String get routineNewAction => '定例タスクを作成';

  @override
  String get routineEmptyTitle => '毎月の定例タスクはありません';

  @override
  String get routineEmptyBody => '毎月のタスクが表示されます。一時停止やスキップができます。';

  @override
  String get routineUngrouped => 'グループなし';

  @override
  String get routineGroupLabel => 'グループ';

  @override
  String get routineGroupHint => '空欄ならグループなし';

  @override
  String routineNextDue(String date) {
    return '次回 $date';
  }

  @override
  String get routinePausedBadge => '一時停止中';

  @override
  String routinePausedUntilDate(String date) {
    return '$dateに再開';
  }

  @override
  String get routineRecentSixLabel => '直近6回';

  @override
  String get routinePeriodDone => '完了';

  @override
  String get routinePeriodPaused => '停止';

  @override
  String get routinePeriodSkipped => 'スキップ';

  @override
  String get routinePeriodSkippedCatchUp => '自動スキップ';

  @override
  String get routinePeriodOverdue => '期限切れ';

  @override
  String get routinePeriodUpcoming => '予定';

  @override
  String get routineCatchUpLabel => '未処理の回';

  @override
  String get routineCatchUpAll => 'すべて期限切れとして追加';

  @override
  String get routineCatchUpLatest => '直近の1回を残し、ほかはスキップ';

  @override
  String get routineCatchUpShortAll => '毎回残す';

  @override
  String get routineCatchUpShortLatest => '直近1回のみ';

  @override
  String get routineLeadDaysLabel => '事前表示日数';

  @override
  String routineLeadDaysValue(int days) {
    return '$days日前から表示';
  }

  @override
  String get routinePauseAction => '一時停止';

  @override
  String get routineResumeAction => '再開';

  @override
  String get routineSkipAction => '今回をスキップ';

  @override
  String get routinePolicyAction => 'グループと方針';

  @override
  String get routinePauseSheetTitle => '定例タスクを一時停止';

  @override
  String get routinePauseDisclosure => '停止中の回は非表示になり、通知と達成率の対象外です。履歴は残ります。';

  @override
  String routinePausePeriodsOption(int count) {
    return '$count回分を停止';
  }

  @override
  String get routinePauseIndefiniteOption => '手動で再開するまで';

  @override
  String get routinePausedToast => '一時停止しました';

  @override
  String get routineResumedToast => '再開しました';

  @override
  String routineSkippedToast(String date) {
    return '$date をスキップしました';
  }

  @override
  String get routinePolicySavedToast => '設定を更新しました';

  @override
  String get routineEditCurrentAction => '今回の内容を編集';

  @override
  String get routineEditFutureAction => '今回以降を編集';

  @override
  String get todoRefineTitle => 'AI 整理';

  @override
  String get todoRefineEntryValue => 'カテゴリ、ステップ、分割';

  @override
  String get todoRefineKindSplit => '分割';

  @override
  String get todoRefineDisclosure =>
      '選択したモデルにタイトル、ID、版、期限と、必要に応じて分類一覧や既存の手順を送ります。原文は送りません。利用枠を使う場合があります。';

  @override
  String get todoRefineGenerateAction => '提案を作成';

  @override
  String get todoRefineAdoptAction => '適用';

  @override
  String todoRefineAdoptSelected(int count) {
    return '選択した $count 件を適用';
  }

  @override
  String todoRefineSuggestionHeading(int count) {
    return '確認待ちの提案（$count 件）';
  }

  @override
  String get todoRefineAppliedToast => '提案を適用しました';

  @override
  String get todoRefineRejectedNotice => '提案を破棄しました。タスクは変更されていません。';

  @override
  String get todoRefineNoActiveCategories => '先に分類を作成してください。';

  @override
  String get todoRefineConsentDenied => '送信は許可されませんでした。タスクは変更されていません。';

  @override
  String get todoRefineAccountRestricted => 'モデルを利用できません。アカウント設定を確認してください。';

  @override
  String get todoRefineStaleConflict => 'タスクが変更されました。提案を作り直してください。';

  @override
  String get todoRefineSourceUndone => '元のタスクが取り消されたか削除され、提案は無効になりました。';

  @override
  String get todoRefineDuplicateIgnored => 'この提案は処理済みです。';

  @override
  String get todoRefineInvalidSuggestion =>
      '提案を適用できません。タスクは変更されていません。再試行してください。';

  @override
  String todoRefineTargetCount(int count) {
    return '$count 件のタスク';
  }

  @override
  String get voiceShortcutTitle => '音声で1件記録';

  @override
  String get voiceShortcutAndroidWidgetEntryTitle => '音声ウィジェット';

  @override
  String get voiceShortcutAndroidWidgetEntryDetail =>
      '音声ウィジェットをタップすると録音を開始します。「今日」は一覧を開きます。';

  @override
  String get voiceShortcutIosEntryTitle => 'ショートカットとコントロールセンター';

  @override
  String get voiceShortcutIosEntryDetail =>
      '対応端末ではショートカット、アクションボタン、コントロールセンターに音声メモを追加できます。ロック解除後、アプリで録音します。';

  @override
  String get voiceShortcutPermissionPausedNotice =>
      '許可後にタップして録音するか、文字を入力してください。';

  @override
  String get voiceShortcutUnsupportedFallbackNotice =>
      'ここでは録音できません。文字でオフライン保存できます。';

  @override
  String get memoryInboxTab => '受信箱';

  @override
  String memoryInboxPendingBanner(int count) {
    return '未確認の記憶 $count 件';
  }

  @override
  String get memoryInboxOpenAction => '確認する';

  @override
  String get memoryInboxEmpty => '確認待ちのメモリはありません';

  @override
  String get memoryInboxHint => '確認した記憶のみ検索と会話で使われます。';

  @override
  String get memoryInboxPausedNotice => '記憶は停止中です。破棄はできます。確認するには記憶を再開してください。';

  @override
  String get memoryReviewSelectAll => 'すべて選択';

  @override
  String get memoryReviewClearSelection => '選択を解除';

  @override
  String memoryReviewSelectedCount(int count) {
    return '$count 件を選択中';
  }

  @override
  String memoryReviewConfirmCount(int count) {
    return '$count 件を確認';
  }

  @override
  String memoryReviewDiscardTitle(int count) {
    return '確認待ちのメモリ $count 件を破棄しますか？';
  }

  @override
  String get memoryReviewDiscardWarning => 'この操作は取り消せません。元の記録は残ります。';

  @override
  String memoryReviewDiscardCount(int count) {
    return '$count 件を破棄';
  }

  @override
  String memoryReviewConfirmedToast(int count) {
    return '$count 件のメモリを確認しました';
  }

  @override
  String memoryReviewDiscardedToast(int count) {
    return '$count 件を破棄しました';
  }

  @override
  String memoryReviewSelectItemSemantics(String content) {
    return '「$content」を選択';
  }

  @override
  String get memoryOccurredAtLabel => '発生日時';

  @override
  String get memoryOccurredUnknown => '不明';

  @override
  String memoryOccurredWithValue(String date) {
    return '発生 $date';
  }

  @override
  String get memoryEntitiesLabel => '関連項目';

  @override
  String get memoryEntityPerson => '人物';

  @override
  String get memoryEntityProject => 'プロジェクト';

  @override
  String get memoryEntityTopic => 'トピック';

  @override
  String get memoryEntityOrganization => '組織';

  @override
  String get memoryEntityTodo => 'タスク';

  @override
  String get memoryEntityCategory => 'カテゴリ';

  @override
  String get memoryEntityTable => 'データ表';

  @override
  String get memoryEntityRecord => 'レコード';

  @override
  String get memorySourceViewMessage => '元のメッセージを見る';

  @override
  String get memorySourceViewTodo => '元のタスクを見る';

  @override
  String get memorySourceViewRecord => '元のレコードを見る';

  @override
  String get memorySourceViewUtterance => '元の発言を見る';

  @override
  String memorySourceFromTodo(String title) {
    return 'タスク「$title」から';
  }

  @override
  String get memorySourceUtteranceTitle => '記録時の発言';

  @override
  String get memorySourceUnavailable => '元の内容は利用できません';

  @override
  String get memoryReviewConflictHeading =>
      '変更された記憶があります。処理せずに一覧を更新しました。選び直してください。';

  @override
  String get memoryReviewConflictEpoch => '記憶が更新されました。処理は行っていません。選び直してください。';

  @override
  String memoryReviewConflictModified(String before, String after) {
    return '変更前「$before」→ 現在「$after」';
  }

  @override
  String memoryReviewConflictRemoved(String before) {
    return '「$before」は処理済みまたは削除済みです';
  }

  @override
  String memoryReviewConflictSourceLost(String before) {
    return '「$before」の参照元が削除されたため確認できません';
  }

  @override
  String get monthlyReviewNotificationTitle => '先月の振り返り';

  @override
  String monthlyReviewNotificationBody(int year, int month) {
    return '$year年$month月の達成状況を確認します。';
  }

  @override
  String monthlyReviewCardTitle(int year, int month) {
    return '$year年$month月の振り返り';
  }

  @override
  String monthlyReviewCardSummary(int completed, int routines) {
    return '先月の完了 $completed 件、今月の定例 $routines 件';
  }

  @override
  String get monthlyReviewDismissSemantics => '今月は表示しない';

  @override
  String get monthlyReviewOpenAction => '月報を見る';

  @override
  String monthlyReviewChatSummary(int completed, int created, int carried) {
    return '完了 $completed 件、新規 $created 件、繰越 $carried 件';
  }

  @override
  String monthlyReviewOpenReportSemantics(int year, int month) {
    return '$year年$month月の月報を見る';
  }

  @override
  String get activityTimelineTitle => 'アクティビティ';

  @override
  String get activityTimelineUnitDay => '日';

  @override
  String get activityTimelineUnitWeek => '週';

  @override
  String get activityTimelineUnitMonth => '月';

  @override
  String get activityTimelinePreviousPeriod => '前の期間';

  @override
  String get activityTimelineNextPeriod => '次の期間';

  @override
  String get activityTimelineBackToCurrent => '現在へ戻る';

  @override
  String get activityTimelineChooseDate => '日付を選択';

  @override
  String activityTimelinePeriodCounts(int created, int completed) {
    return '追加 $created  完了 $completed';
  }

  @override
  String get activityTimelineKindCreated => '作成';

  @override
  String get activityTimelineKindCompleted => '完了';

  @override
  String get activityTimelineKindRescheduled => '期限変更';

  @override
  String get activityTimelineKindCancelled => '中止';

  @override
  String get activityTimelineUndoneBadge => '取消済み';

  @override
  String get activityTimelineAllCategories => 'すべての分類';

  @override
  String get activityTimelineSearchHint => 'タイトル、メモ、元の発言を検索';

  @override
  String get activityTimelineEmptyPeriod => 'この期間の記録はありません';

  @override
  String get activityTimelineEmptyFiltered => '一致する記録はありません';

  @override
  String get activityTimelineUpdatedNotice => '記録が更新されました。再読み込みしてください。';

  @override
  String get activityTimelineLoadFailed => '読み込めませんでした。再試行してください。';

  @override
  String activityTimelineDueLabel(String due) {
    return '期限 $due';
  }

  @override
  String get activityTimelineDueCleared => '期限を解除';

  @override
  String get activityTimelineViewTranscript => '元の発言';

  @override
  String get activityTimelineNoTranscript => '元の発言なし';

  @override
  String get activityTimelineTranscriptCleared => '元の発言を削除済み';

  @override
  String get activityTimelineChatSource => 'チャットから作成';

  @override
  String get activityTimelineSourceSheetTitle => '記録の元データ';

  @override
  String get activityTimelineNoTranscriptDetail => 'このタスクには元の発言がありません。';

  @override
  String get activityTimelineTranscriptClearedDetail =>
      '元の発言は削除されました。タスク自体は残っています。';

  @override
  String get activityTimelineSourceDeletedNotice => '元のタスクは削除されています。';

  @override
  String get activityTimelineOpenTask => 'タスクの詳細を見る';

  @override
  String get activityTimelineOpenChat => '元のチャットを開く';

  @override
  String get activityTimelineClearTranscriptAction => '元の発言を削除';

  @override
  String get activityTimelineClearTranscriptConfirm =>
      '元の発言は完全に削除されます。タスクは残ります。';

  @override
  String get activityTimelineCaptureSourceVoice => '音声記録の元の発言';

  @override
  String get activityTimelineCaptureSourceText => 'クイック記録のテキスト';

  @override
  String get activityTimelineOnThisDayTitle => 'あの日の今日';

  @override
  String get activityTimelineLastMonthToday => '先月の今日';

  @override
  String get activityTimelineLastYearToday => '去年の今日';

  @override
  String get activityTimelineDismissForever => '今後表示しない';

  @override
  String get activityTimelineExportMonthlyAction => '月間記録を書き出す';

  @override
  String get activityTimelineExportSheetTitle => '月間 Markdown の書き出し';

  @override
  String get activityTimelineExportNotice =>
      '選択した月の記録を平文で書き出します。削除済みの記録、取り消した操作、クイック記録の原文は含まれません。';

  @override
  String activityTimelineExportConfirmMonth(String month) {
    return '$month を書き出す';
  }

  @override
  String activityTimelineMarkdownHeading(String month) {
    return '月間アクティビティ記録 $month';
  }

  @override
  String activityTimelineMarkdownRange(String range) {
    return '対象期間: $range';
  }

  @override
  String activityTimelineMarkdownSummary(
    int total,
    int created,
    int completed,
    int rescheduled,
    int cancelled,
  ) {
    return '有効な記録: $total（作成 $created / 完了 $completed / 期限変更 $rescheduled / 中止 $cancelled）';
  }

  @override
  String confirmForgetMemory(String content) {
    return 'このメモリを削除しますか？\n$content';
  }

  @override
  String get standingMemory => '常時適用するルール';

  @override
  String get memoryScopeLabel => '適用範囲';

  @override
  String get memoryTopicLabel => 'トピック';

  @override
  String get memoryAliasLabel => '別名';

  @override
  String get memoryRecallLabel => '参照回数';

  @override
  String get memoryRhythm => '生活リズム';

  @override
  String get memoryRouting => '分類ルール';

  @override
  String get memoryAliasKind => '用語';

  @override
  String get memoryProcedure => '手順';

  @override
  String get memoryBoundary => '避けること';

  @override
  String get memoryReplacesRule => '確認すると以前のルールを置き換えます';
}
