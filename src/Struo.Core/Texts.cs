// Spoke-Struo. Licensed under the Apache License 2.0.
// The words Struo's window shows. The code writes them in English; when Roda is in Norwegian, or without Roda
// when Windows is, they are shown in Norwegian. A text that is missing here stays English. TextsTests checks that
// every Texts.Of("...") has a line here.

using System.Collections.Generic;
using System.Globalization;

namespace Struo.Core
{
    public static class Texts
    {
        /// <summary>Set once, at the start.</summary>
        public static bool ShowNorwegian { get; set; }

        /// <param name="wanted">STRUO_LANGUAGE ("nb" or "en"): replaces the others.</param>
        /// <param name="roda">Roda's language ("nb_NO"): null without Roda, "" when nobody has chosen one: Roda is in English then, whatever Windows is in.</param>
        public static bool Choose(string wanted, string roda, CultureInfo windows) =>
            !string.IsNullOrWhiteSpace(wanted) ? IsNorwegian(wanted.Trim().ToLowerInvariant())
            : roda != null ? roda == "nb_NO"
            : IsNorwegian(windows.TwoLetterISOLanguageName);

        private static bool IsNorwegian(string code) => code is "nb" or "nn" or "no"; // Bokmål, Nynorsk

        /// <summary>The text in the user's language, with the values put in at {0}, {1}...</summary>
        public static string Of(string english, params object[] values) => In(ShowNorwegian, english, values);

        public static string In(bool norwegian, string english, params object[] values)
        {
            string text = norwegian && Norwegian.TryGetValue(english, out string shown) ? shown : english;
            return values.Length == 0 ? text : string.Format(CultureInfo.CurrentCulture, text, values);
        }

        public static readonly IReadOnlyDictionary<string, string> Norwegian = new Dictionary<string, string>
        {
            // The window
            ["Pictures"] = "Bilder",
            ["Terminal"] = "Terminal",
            ["About"] = "Om",
            ["Close Struo"] = "Lukk Struo",
            ["Cancel"] = "Avbryt",
            ["These programs are still running in Struo: {0}.\n\nIf you close Struo, they end, and you can lose unsaved work."] = "Disse programmene kjører fortsatt i Struo: {0}.\n\nHvis du lukker Struo, avsluttes de, og du kan miste arbeid som ikke er lagret.",

            // The Pictures tab
            ["No preview"] = "Ingen forhåndsvisning",
            ["Copy request"] = "Kopier forespørsel",
            ["Copies a request for a new picture; paste it into any AI"] = "Kopierer en forespørsel om et nytt bilde. Lim den inn i et KI-verktøy.",
            ["Describe a new picture, or a change to the chosen one..."] = "Beskriv et nytt bilde, eller en endring av det valgte...",
            ["Folders ▾"] = "Mapper ▾",
            ["The folders Struo watches"] = "Mappene som Struo følger med på",
            ["Edit"] = "Rediger",
            ["Copies a request to change this picture, with the words in the box; paste it into any AI"] = "Kopierer en forespørsel om å endre bildet, med teksten i feltet. Lim den inn i et KI-verktøy.",
            ["Variation"] = "Variant",
            ["Copies a request for another version of this picture; paste it into any AI"] = "Kopierer en forespørsel om en annen versjon av bildet. Lim den inn i et KI-verktøy.",
            ["Use in project"] = "Bruk i prosjekt",
            ["Copies the picture file into your project folder (chosen under Folders)"] = "Kopierer bildefilen til prosjektmappen din (velges under Mapper)",
            ["Copy picture"] = "Kopier bilde",
            ["Copies the picture itself"] = "Kopierer selve bildet",
            ["Copy path"] = "Kopier bane",
            ["Copies the file's path, for an AI in a console"] = "Kopierer banen til filen, til et KI-verktøy i en terminal",
            ["Path copied."] = "Banen er kopiert.",
            ["Show in folder"] = "Vis i mappe",
            ["Opens the folder in File Explorer"] = "Åpner mappen i Filutforsker",
            ["Cannot make {0}: {1}"] = "Kan ikke opprette {0}: {1}",
            ["Watching {0}"] = "Følger med på {0}",
            ["Watching {0} and {1} more"] = "Følger med på {0} og {1} til",
            ["New picture: {0}"] = "Nytt bilde: {0}",
            ["No pictures yet.\n\nAsk any AI to save a picture in\n{0}\nand it shows up here. Pictures you download show up too."] = "Ingen bilder ennå.\n\nBe et KI-verktøy om å lagre et bilde i\n{0}\nså vises det her. Bilder du laster ned, vises også.",
            ["Windows cannot show this picture. Try to open it in another program."] = "Windows kan ikke vise dette bildet. Prøv å åpne det i et annet program.",
            ["Describe the picture first."] = "Beskriv bildet først.",
            ["Request copied. Paste it into any AI."] = "Forespørselen er kopiert. Lim den inn i et KI-verktøy.",
            ["Write what to change in the box first, then press Edit."] = "Skriv først i feltet hva som skal endres. Trykk så på Rediger.",
            ["Picture copied."] = "Bildet er kopiert.",
            ["Copied to {0}"] = "Kopiert til {0}",
            ["Copy pictures to this project folder"] = "Kopier bilder til denne prosjektmappen",
            ["Project folder: {0}"] = "Prosjektmappe: {0}",
            ["Open {0}"] = "Åpne {0}",
            ["{0}  (new pictures only)"] = "{0}  (bare nye bilder)",
            ["{0}  (with subfolders)"] = "{0}  (med undermapper)",
            ["Stop watching"] = "Slutt å følge med",
            ["Watch another folder..."] = "Følg med på en mappe til...",
            ["Watch this folder and its subfolders for pictures"] = "Følg med på bilder i denne mappen og undermappene",
            ["Choose project folder..."] = "Velg prosjektmappe...",
            ["Project folder: {0}..."] = "Prosjektmappe: {0}...",
            ["Something went wrong: {0}"] = "Noe gikk galt: {0}",

            // The Terminal tab
            ["Open Claude Code in a terminal. It also keeps the usage limits that Roda shows up to date."] = "Åpne Claude Code i en terminal. Den holder også bruksgrensene som Roda viser, oppdatert.",
            ["Open the Antigravity CLI (agy) in a terminal"] = "Åpne Antigravity CLI (agy) i en terminal",
            ["Open PowerShell in a terminal"] = "Åpne PowerShell i en terminal",
            ["Split right"] = "Del mot høyre",
            ["Show the open terminals side by side"] = "Vis de åpne terminalene side om side",
            ["Split down"] = "Del nedover",
            ["Show the open terminals one above the other"] = "Vis de åpne terminalene over hverandre",
            ["Close pane"] = "Lukk rute",
            ["Close the chosen terminal"] = "Lukk den valgte terminalen",
            ["Copy"] = "Kopier",
            ["Copy the selected text (Ctrl+Shift+C)"] = "Kopier den merkede teksten (Ctrl+Shift+C)",
            ["Paste"] = "Lim inn",
            ["Paste into the chosen terminal (Ctrl+Shift+V)"] = "Lim inn i den valgte terminalen (Ctrl+Shift+V)",
            ["Smaller text"] = "Mindre tekst",
            ["Larger text"] = "Større tekst",
            ["Folder:"] = "Mappe:",
            ["The folder that new terminals start in"] = "Mappen som nye terminaler starter i",
            ["Folder not found: {0}"] = "Fant ikke mappen: {0}",
            ["Terminal: {0}"] = "Terminal: {0}",
            ["{0} is still running. If you close it, the program ends, and you can lose unsaved work."] = "{0} kjører fortsatt. Hvis du lukker ruten, avsluttes programmet, og du kan miste arbeid som ikke er lagret.",
            ["No terminal is open."] = "Ingen terminal er åpen.",
            ["To open a terminal, choose Claude Code, agy or PowerShell above."] = "Velg Claude Code, agy eller PowerShell ovenfor for å åpne en terminal.",
            ["Restart"] = "Start på nytt",
            ["Started {0}"] = "Startet {0}",
            ["Could not start {0}: {1}"] = "Kunne ikke starte {0}: {1}",
            ["{0} exited ({1})"] = "{0} er avsluttet ({1})",
            ["Could not copy: the clipboard is busy."] = "Kunne ikke kopiere: utklippstavlen er opptatt.",
            ["Could not paste: the clipboard is busy."] = "Kunne ikke lime inn: utklippstavlen er opptatt.",

            // The About window
            ["About Struo"] = "Om Struo",
            ["verb, Latin: I build, I arrange"] = "verb, latin: jeg bygger, jeg ordner",
            ["to build; to put in order, to arrange."] = "å bygge; å sette i orden, å ordne.",
            ["a program that shows the pictures your AI tools make, as soon as they are saved, and opens AI tools in terminals. Struo itself never goes online. The programs that you open in a terminal can."] = "et program som viser bildene KI-verktøyene dine lager, så snart de er lagret, og som åpner KI-verktøy i terminaler. Struo selv går aldri på nettet. Programmene du åpner i en terminal, kan gjøre det.",
            ["Send feedback..."] = "Send tilbakemelding...",
            ["Opens a public page on GitHub, with Struo's version and Windows' build filled in.\nNothing is sent until you send it there."] = "Åpner en offentlig side på GitHub, der versjonen av Struo og Windows er fylt inn.\nIngenting sendes før du sender det der.",
            ["Version {0}, built {1}"] = "Versjon {0}, bygd {1}",
            ["Struo on GitHub"] = "Struo på GitHub",
            ["Built with "] = "Bygd med ",
            [" and "] = " og ",
            [". The "] = ". ",
            [" is an extra download."] = " må lastes ned i tillegg.",
            ["made by erlbon"] = "laget av erlbon",
            ["Could not open the page: {0}"] = "Kunne ikke åpne siden: {0}",
        };
    }
}
