export interface TicketTypeDto {
  id: string;
  name: string;
  nameMy: string | null;
  /** Price right now (after any timed step). */
  priceMmk: number;
  basePriceMmk?: number;
  nextPrice?: { priceMmk: number; startsAt: string } | null;
  /** Organizer view only: every timed step, past and future. */
  priceSteps?: { startsAt: string; priceMmk: number }[];
  quota: number;
  remaining: number;
  sold?: number;
  maxPerOrder: number;
  deliveryMode: string;
  /** Present only for a ticket type priced per whole table (quota, sold and remaining then count tables). */
  unit?: 'TABLE';
}

export interface EventDto {
  id: string;
  slug: string;
  status: string;
  title: string;
  titleMy: string | null;
  summary: string | null;
  summaryMy: string | null;
  description?: string | null;
  descriptionMy?: string | null;
  rejectionReason?: string | null;
  coverImageKey: string | null;
  coverImageUrl: string | null;
  format: string;
  visibility: string;
  isFree: boolean;
  minPriceMmk: number | null;
  startsAt: string;
  endsAt: string;
  /** When the event was cancelled (a cancelled event only; may be missing on older ones). */
  cancelledAt?: string | null;
  publishedAt: string | null;
  category: { id: string; slug: string; nameEn: string; nameMy: string | null };
  venue: {
    name: string;
    nameMy: string | null;
    address: string | null;
    city: string;
    mapUrl?: string | null;
    directions?: string | null;
    directionsMy?: string | null;
    latitude?: number | null;
    longitude?: number | null;
  } | null;
  organization: { id: string; name: string; slug: string; kycStatus: string; logoUrl?: string | null };
  ageMin?: number | null;
  dressCode?: string | null;
  dressCodeMy?: string | null;
  languages?: string | null;
  languagesMy?: string | null;
  parking?: string | null;
  parkingMy?: string | null;
  accessibility?: string | null;
  accessibilityMy?: string | null;
  whatToBring?: string | null;
  whatToBringMy?: string | null;
  terms?: string | null;
  termsMy?: string | null;
  refundPolicy?: string | null;
  refundPolicyMy?: string | null;
  transfersEnabled?: boolean;
  transferCutoffHours?: number;
  /** Whole hours before the start when take-back and send-to-someone-else close; missing = off. */
  placeChangesCloseHours?: number | null;
  sessions?: {
    id: string; title: string; titleMy: string | null; description: string | null; descriptionMy: string | null; location: string | null; startsAt: string; endsAt: string;
    // Conference guide only (switch on)
    kind?: string | null; kindMy?: string | null; dressCode?: string | null; dressCodeMy?: string | null; doorsAt?: string | null;
    note?: string | null; noteMy?: string | null; groupIds?: string[]; performerIds?: string[];
  }[];
  performers?: { id: string; name: string; nameMy: string | null; role: string | null; roleMy: string | null; bio: string | null; bioMy: string | null; photoKey: string | null; photoUrl: string | null }[];
  media?: { id: string; key: string; url: string; caption: string | null; captionMy: string | null }[];
  faqs?: { id: string; question: string; questionMy: string | null; answer: string; answerMy: string | null }[];
  /** Conference guide switch. The fields below are present only when it is on (organizer view: every card). */
  conferenceGuide?: boolean;
  groups?: GuideGroupDto[];
  dayNotes?: { day: string; title: string | null; titleMy: string | null; body: string; bodyMy: string | null }[];
  infoCards?: InfoCardDto[];
  /** Event community switch. The fields below are present only when it is on (organizer view). */
  community?: boolean;
  attendeeListMode?: 'OPT_IN' | 'DEFAULT_LISTED';
  needsLeads?: boolean;
  companiesPublic?: boolean;
  companies?: CompanyDto[];
  attendeeListDefaultSince?: string | null;
  ticketTypes: TicketTypeDto[];
  groupDiscounts?: { minQuantity: number; percentBp: number }[];
  /** Set when the event has a venue seat map */
  seating?: { seatMapVersionId: string; venueName: string | null } | null;
  soldOut: boolean;
}

export interface CategoryDto {
  id: string;
  slug: string;
  nameEn: string;
  nameMy: string | null;
  children: { id: string; slug: string; nameEn: string; nameMy: string | null }[];
}

export interface GuideGroupDto {
  id: string;
  name: string;
  nameMy: string | null;
  color: string | null;
  /** Organizer view only */
  ticketTypeIds?: string[];
}

export interface InfoCardDto {
  id: string;
  kind: 'CARD' | 'EMERGENCY' | 'CONTACT';
  icon: string;
  title: string;
  titleMy: string | null;
  body: string | null;
  bodyMy: string | null;
  phones: { label: string; labelMy: string; number: string }[];
  isPublic: boolean;
}

export interface CompanyDto {
  id: string;
  name: string;
  nameMy: string | null;
  logoKey: string | null;
  logoUrl: string | null;
  description: string | null;
  descriptionMy: string | null;
  website: string | null;
  label: string | null;
  labelMy: string | null;
  groupIds: string[];
}

/** Event community, staff side. Only what the person chose to show; never an account phone. */
export interface StaffPersonDto {
  userId: string;
  name: string;
  company: string | null;
  jobTitle: string | null;
  headline: string | null;
  photoUrl: string | null;
  listedByDefault: boolean;
  state: 'LISTED' | 'REMOVED';
  source: 'JOINED' | 'DEFAULT';
  visible: boolean;
  /** Set for a removed person, who carries nothing else (no contacts, company, title, headline or photo) */
  removedAt?: string | null;
}

export interface ContactDto {
  kind: 'EMAIL' | 'PHONE' | 'LINK' | string;
  value: string;
  label: string | null;
}

export interface ModerationPostDto {
  id: string;
  kind: 'NEED' | 'OFFER';
  body: string;
  createdAt: string;
  author: {
    userId: string;
    name: string;
    company: string | null;
    jobTitle: string | null;
    headline: string | null;
    photoUrl: string | null;
    listedByDefault: boolean;
    state: 'NONE' | 'LISTED' | 'HIDDEN' | 'REMOVED';
  };
  removedAt: string | null;
  deletedByAuthor: boolean;
  reports: { count: number; reasons: string[] };
}

export interface AdminReportDto extends ModerationPostDto {
  event: { id: string; title: string; organizationId: string };
}

export interface AdminProfileDto {
  userId: string;
  name: string;
  company: string | null;
  jobTitle: string | null;
  headline: string | null;
  photoUrl: string | null;
  contacts: ContactDto[];
  exists: boolean;
}
