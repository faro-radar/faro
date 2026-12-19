export const ORG = 'faro-radar';
export const ORG_URL = `https://github.com/${ORG}`;
export const REPO_URL = `${ORG_URL}/faro`;
export const ACTIONS_URL = `${REPO_URL}/actions`;
export const SECURITY_URL = `${ORG_URL}/.github/blob/main/SECURITY.md`;
export const MANIFESTO_URL = `${REPO_URL}/blob/main/docs/MANIFESTO.md`;
export const workflowUrl = (file: string) => `${ACTIONS_URL}/workflows/${file}`;

/** The two pages of the site. */
export const HOME_URL = import.meta.env.BASE_URL;
export const DEVELOPERS_URL = `${import.meta.env.BASE_URL}sviluppatori/`;
