import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';

export interface ChatPalette {
  canvas: string;
  surface: string;
  field: string;
  ink: string;
  muted: string;
  line: string;
  accent: string;
  onAccent: string;
  outgoing: string;
  onOutgoing: string;
  danger: string;
  avatar: string[];
}

const day: ChatPalette = {
  canvas: '#F0F5F3', surface: '#FFFFFF', field: '#EBF1EF', ink: '#152C28', muted: '#526762',
  line: '#D8E3DF', accent: '#006B52', onAccent: '#FFFFFF', outgoing: '#C6F2DC', onOutgoing: '#103F31',
  danger: '#B42436', avatar: ['#C6F2DC', '#D4E7FC', '#E8DDFA', '#FFE6C8', '#FBDDE1']
};

const night: ChatPalette = {
  canvas: '#0F1817', surface: '#1B2927', field: '#273936', ink: '#EDF7F3', muted: '#A9BEB8',
  line: '#354945', accent: '#72E2B5', onAccent: '#092E23', outgoing: '#14513F', onOutgoing: '#EDFFF6',
  danger: '#FF98A5', avatar: ['#205844', '#2A4560', '#493862', '#60432C', '#633C47']
};

export function chatPalette(mode: string, system: number): ChatPalette {
  return mode === 'dark' || (mode === 'system' && system === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) ?
    night : day;
}

export function avatarTone(id: string, palette: ChatPalette): string {
  let index: number = 0;
  for (let i: number = 0; i < id.length; i++) {
    index = (index * 31 + id.charCodeAt(i)) % palette.avatar.length;
  }
  return palette.avatar[index];
}

export function avatarInitial(name: string): string {
  const first: string = Array.from(name.trim().replace(/^[@#!]/, ''))[0] || '·';
  return first.toUpperCase();
}

export const feedbackDuration: number = 160;
