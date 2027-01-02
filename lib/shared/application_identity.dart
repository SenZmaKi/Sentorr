/// Installation identity is independent of the formats shared with peers.
abstract final class ApplicationIdentity {
  static const channel = String.fromEnvironment(
    'UPDATE_CHANNEL',
    defaultValue: 'stable',
  );
  static const nightly = channel == 'nightly';
  static const name = nightly ? 'Sentorr Nightly' : 'Sentorr';
  static const packageName = nightly
      ? 'com.sentorr.sentorr.nightly'
      : 'com.sentorr.sentorr';
  static const dataDirectory = nightly ? 'SentorrNightlyData' : 'SentorrData';
  static const credentialsAccount = nightly
      ? 'com.sentorr.sentorr.nightly.credentials'
      : 'com.sentorr.sentorr.credentials';
  static const credentialPrefix = nightly ? 'nightly_' : '';
  static const windowsAppId = nightly
      ? 'Sentorr.Sentorr.Nightly'
      : 'Sentorr.Sentorr.App';
  static const windowsNotificationsId = nightly
      ? '5d0c6b1e-3f0a-4c52-9b7e-6a1f2e8d4c37'
      : '82f22417-abca-47dd-9e74-19da7c0f1c15';
  static const driveBackupName = 'sentorr-backup.json';
  static const returnLink = nightly
      ? 'sentorr-nightly://return'
      : 'sentorr://return';
}
