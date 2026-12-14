const discordAppId = '1581778313590997185';
const trainyUrl = 'https://rbc.trainy.app/v5';

const liveUrl = String.fromEnvironment('LIVE_URL');
const utd2Url = String.fromEnvironment('UTD2_URL');
const utd2ClientId = String.fromEnvironment('UTD2_CLIENT_ID');
const utd2ApiKey = String.fromEnvironment('UTD2_API_KEY');

const highspeed = {'ICE'};

List<String> missingDefines() => [
  if (liveUrl.isEmpty) 'LIVE_URL',
  if (utd2Url.isEmpty) 'UTD2_URL',
  if (utd2ClientId.isEmpty) 'UTD2_CLIENT_ID',
  if (utd2ApiKey.isEmpty) 'UTD2_API_KEY',
];
