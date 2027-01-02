// Shared typed contract between the native Swift/AppKit host and the React WebViews.
// Security invariant: API keys, filesystem paths, and full-resolution PNGs never cross into WebView state.

export type PaneId = 'quick' | 'research';

export type ResearchTransition = 'idle' | 'opening' | 'closing';

export interface DragRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export type FolderStatus = 'ready' | 'indexing' | 'unavailable' | 'empty';

export interface CourseFolderItem {
  id: string;
  name: string; // Disambiguated basename (never a full filesystem path)
  status: FolderStatus;
  detail: string; // e.g. "12 files · 184 pages", "Indexing…", "Folder unavailable"
}

export interface QuickMessage {
  id: string;
  userText: string;
  previews: string[]; // Base64 re-encoded <=300px JPEG thumbnails only
  answer: string;
  selected: number; // 0-based active version index
  count: number; // Total versions >= 1
}

export interface DraftThumbnail {
  id: string;
  preview: string; // Base64 <=300px JPEG thumbnail
}

export type AudioPhase = 'connecting' | 'recording' | 'transcribing';

export interface AudioBannerState {
  active: boolean;
  mode: 'call' | 'dictation';
  phase: AudioPhase;
  recording: boolean;
  ready: boolean;
  timer: string; // e.g. "0:08", "Connecting…", "Transcribing…"
  sourceLabel: string; // "Zoom", "Discord", or "Microphone"
  providerLabel: string;
  hasMenuIndicator: boolean;
}

export interface QuickState {
  revision: number;
  messages: QuickMessage[];
  pendingUserText: string;
  pendingPreviews: string[];
  streamingAnswer: string;
  isStreaming: boolean;
  regeneratingIndex: number | null;
  anchorIndex: number; // -1 when not restoring scroll to an anchor
  draft: string;
  draftRevision: number; // Increments when Swift pushes a recovered/edited/dictated/cleared draft
  draftImages: DraftThumbnail[];
  stoppedPrompt: string;
  busy: boolean;
  importing: boolean;
  acceptsSteer: boolean;
  canSubmit: boolean;
  canResearch: boolean;
  status: string;
  error: string | null;
  callAppName: string;
  captureDisplay: boolean;
  captureShortcut: string;
  collectShortcut: string;
  collecting: boolean;
  sendingPages: boolean;
  callShortcut: string;
  liveCallShortcut: string;
  liveCallActive: boolean;
  liveCallTimer: string;
  liveCallHasSpeech: boolean;
  providerLabel: string;
  modelLabel: string;
  effortLabel: string;
  webSearchEnabled: boolean;
  availableUpdateVersion: string | null;
  audio: AudioBannerState | null;
}

export interface LectureSource {
  document: string;
  title: string;
  page: number;
  folder?: string | null;
}

export interface ResearchMessage {
  id: string;
  question: string;
  previews: string[];
  attachmentNames: string[];
  answer: string;
  steps: string[];
  sources: LectureSource[];
  incomplete: boolean;
  selected: number;
  count: number;
}

export type ResearchPhase = 'ready' | 'indexing' | 'importing' | 'running' | 'done' | 'blocked';

export interface ResearchMicState {
  active: boolean;
  phase: AudioPhase;
  label: string; // "Connecting…", "0:05", "Transcribing…"
  ready: boolean;
}

export interface ResearchState {
  conversationId: string;
  version: number;
  anchor: number;
  anchorIndex: number; // -1 when not restoring scroll to a message anchor
  phase: ResearchPhase;
  subject: string;
  folderName: string;
  folderCount: string;
  folders: CourseFolderItem[];
  canEditFolders: boolean;
  error: string | null;
  webSearchEnabled: boolean;
  effortLabel: string;
  providerLabel: string;
  messages: ResearchMessage[];
  draft: string;
  draftRevision: number;
  restoreMode: '' | 'edit' | 'recover' | 'append';
  restoredText: string;
  attachments: string[];
  attachmentPreviews: DraftThumbnail[];
  stoppedPrompt: string;
  mic: ResearchMicState | null;
}

export interface PanelLayoutState {
  researchOpen: boolean;
  researchOnLeft: boolean;
  quickInFront: boolean;
  activePane: PaneId;
  researchTransition: ResearchTransition;
  compactWidth: number | null; // Width of Quick alone during a native resize
}

export interface PanelState {
  layout: PanelLayoutState;
  quick: QuickState;
  research: ResearchState | null;
}

export interface PageContent {
  text: string;
  image: string; // Base64 JPEG/PNG scan when present, empty string for plain text
}

export type QuickMessageAction =
  | 'copy'
  | 'copyPrompt'
  | 'edit'
  | 'retry'
  | 'previous'
  | 'next'
  | 'research';

export type ResearchMessageAction = 'copy' | 'copyPrompt' | 'edit' | 'retry' | 'previous' | 'next';

export type PanelCommand =
  | { type: 'windowDrag' }
  | { type: 'setDragRegions'; regions: DragRect[]; excluded: DragRect[]; overlayOpen: boolean }
  | { type: 'setActivePane'; pane: PaneId }
  | { type: 'focusPane'; pane: PaneId }
  | { type: 'openResearch'; index?: number }
  | { type: 'closeResearch' }
  | { type: 'openSettings' }
  | { type: 'hidePanel' }
  | { type: 'newChat' }
  | { type: 'quick.setDraft'; text: string }
  | { type: 'quick.submit'; text: string; revision: number; draftRevision: number; steering: boolean }
  | { type: 'quick.stop' }
  | { type: 'quick.cancel' }
  | { type: 'quick.attachFiles' }
  | { type: 'quick.capture' }
  | { type: 'quick.paste' }
  | { type: 'quick.recordCall' }
  | { type: 'quick.toggleLiveCall' }
  | { type: 'quick.answerLiveCall' }
  | { type: 'quick.removeDraftImage'; key: string }
  | { type: 'quick.dictate' }
  | { type: 'quick.stopRecording' }
  | { type: 'quick.sendDictation' }
  | { type: 'quick.copyStopped' }
  | { type: 'quick.editStopped' }
  | { type: 'quick.resendStopped'; text: string }
  | {
      type: 'quick.messageAction';
      revision: number;
      index: number;
      action: QuickMessageAction;
    }
  | { type: 'research.setDraft'; text: string }
  | { type: 'research.send'; text: string }
  | { type: 'research.steer'; text: string; messageId: string }
  | { type: 'research.stop' }
  | { type: 'research.chooseFolder' }
  | { type: 'research.removeFolder'; id?: string }
  | { type: 'research.attach' }
  | { type: 'research.detach'; key: string }
  | { type: 'research.micStart' }
  | { type: 'research.micFinish' }
  | { type: 'research.micSend' }
  | { type: 'research.micCancel' }
  | { type: 'research.copyStopped' }
  | { type: 'research.editStopped' }
  | {
      type: 'research.messageAction';
      index: number;
      action: ResearchMessageAction;
    }
  | { type: 'research.openPage'; index: number; key: string };

// --- Settings Window Contract ---

export type SettingsTab = 'overview' | 'answers' | 'research' | 'shortcuts' | 'sharing';
export type SettingsMode = 'onboarding' | 'settings';
export type OnboardingStep = 'permissions' | 'provider';
export type ScreenCaptureStatus = 'idle' | 'confirming' | 'needsConfirmation' | 'verified';
export type MicAccessStatus = 'allowed' | 'notDetermined' | 'denied';
export type ReasoningEffort = 'minimal' | 'low' | 'medium' | 'high' | 'xhigh' | 'max';
export type MenuIconVisibility = 'always' | 'outsideZoom' | 'never';
export type FloatingBarMode = 'liveCall' | 'always';
export type LiveLanguage = 'auto' | 'en' | 'ru' | 'uk';
export type ShortcutName = 'askScreen' | 'collectPage' | 'askRegion' | 'askCall' | 'toggleLiveCall' | 'toggleAnswer';
export type CallSourceId = string; // 'system' (All system audio) or an app bundle identifier

export interface AudioSourceOption {
  id: CallSourceId;
  label: string;
}

export interface ShortcutSlot {
  name: ShortcutName;
  label: string; // e.g. "⌥A" or "" when unassigned
  unavailable: boolean;
  tested: boolean;
  recording: boolean;
  alternateLabel: string | null;
  validationError: string | null;
}

export interface SettingsDraft {
  api: boolean;
  base: string;
  codexModel: string;
  codexEffort: ReasoningEffort;
  webSearch: boolean;
  apiModel: string;
  source: CallSourceId;
  display: boolean; // false = active window, true = display under pointer
  instructions: string;
  extraCaptureProtection: boolean;
  menuIcon: MenuIconVisibility;
  floatingBar: FloatingBarMode;
  liveLanguage: LiveLanguage;
  researchFolders: CourseFolderItem[];
}

export type ResearchIndexStatus = 'idle' | 'indexing' | 'ready' | 'partial' | 'error';

export interface SettingsState {
  version: number;
  appliedSeq?: number;
  mode: SettingsMode;
  onboardingStep: OnboardingStep;
  appVersion: string;
  appBuild: string;
  activeTab: SettingsTab;
  draft: SettingsDraft;
  audioSources: AudioSourceOption[];
  hasUnsavedChanges: boolean;
  hasStoredApiKey: boolean; // Never expose actual Keychain secrets
  codexInstalled: boolean;
  providerDisplay: string;
  screenAllowed: boolean;
  screenRequested: boolean;
  screenCaptureStatus: ScreenCaptureStatus;
  micStatus: MicAccessStatus;
  updatesConfigured: boolean;
  canCheckForUpdates: boolean;
  automaticUpdateChecks: boolean;
  availableUpdateVersion: string | null;
  liveModelsReady: boolean;
  liveModelsBytes: number;
  availableEfforts: ReasoningEffort[];
  effortsLoading: boolean;
  catalogError: string | null;
  shortcuts: ShortcutSlot[];
  hasUnavailableShortcuts: boolean;
  researchIndexStatus: ResearchIndexStatus;
  researchIndexSummary: string;
  statusMessage: string | null;
  statusIsError: boolean;
}

export type SettingsDraftPatch = Partial<Omit<SettingsDraft, 'researchFolders'>>;

export type SettingsCommand =
  | { type: 'windowDrag' }
  | { type: 'setDragRegions'; regions: DragRect[]; excluded: DragRect[]; overlayOpen: boolean }
  | { type: 'close' }
  | { type: 'setTab'; seq?: number; tab: SettingsTab }
  | { type: 'setOnboardingStep'; seq?: number; step: OnboardingStep }
  | { type: 'openFullSettings'; tab?: SettingsTab }
  | { type: 'completeOnboarding'; apiKeyInput: string }
  | { type: 'updateDraft'; seq?: number; patch: SettingsDraftPatch }
  | { type: 'deleteApiKey' }
  | { type: 'addCourseFolders' }
  | { type: 'removeCourseFolder'; id: string }
  | { type: 'reindexCourseFolders' }
  | { type: 'beginShortcutRecord'; name: ShortcutName }
  | { type: 'cancelShortcutRecord' }
  | { type: 'clearShortcut'; name: ShortcutName }
  | { type: 'replaceShortcut'; name: ShortcutName }
  | { type: 'retryShortcuts' }
  | { type: 'requestScreenAccess' }
  | { type: 'requestMicAccess' }
  | { type: 'relaunchApp' }
  | { type: 'checkForUpdates' }
  | { type: 'clearLiveModels' }
  | { type: 'save'; apiKeyInput: string; requestAccess: boolean }
  | { type: 'quitApp' };

// Lightweight streaming delta pushed without re-serializing full history
export interface StreamDeltaPayload {
  target: PaneId;
  revision: number;
  text: string;
}

declare global {
  interface Window {
    mathReady?: Promise<boolean>;
    slipglassPanel?: {
      setState: (state: PanelState) => void;
      setStreamText: (payload: StreamDeltaPayload) => void;
      setAudioLevel: (target: PaneId, level: number) => void;
    };
    slipglassSettings?: {
      setState: (state: SettingsState) => void;
    };
    webkit?: {
      messageHandlers?: {
        slipglassPanel?: {
          postMessage: (command: PanelCommand) => Promise<unknown>;
        };
        slipglassSettings?: {
          postMessage: (command: SettingsCommand) => Promise<unknown>;
        };
      };
    };
  }
}
