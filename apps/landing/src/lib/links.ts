export const ORG = 'faro-radar';
export const ORG_URL = `https://github.com/${ORG}`;
export const REPO_URL = `${ORG_URL}/faro`;
export const ACTIONS_URL = `${REPO_URL}/actions`;
export const SECURITY_URL = `${ORG_URL}/.github/blob/main/SECURITY.md`;
export const MANIFESTO_URL = `${REPO_URL}/blob/main/docs/MANIFESTO.md`;
export const workflowUrl = (file: string) => `${ACTIONS_URL}/workflows/${file}`;
