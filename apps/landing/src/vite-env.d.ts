/// <reference types="vite/client" />

declare module 'virtual:faro-stack' {
  export const crates: Record<string, string>;
  export const packages: Record<string, string>;
}

declare module '@mobile/*?raw' {
  const source: string;
  export default source;
}
