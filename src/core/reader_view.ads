with Mono_Frame;
with Page_Layout;
with Status_Bar;
with Text_Metrics;
with Truetype;

--  The Reader screen: the status bar with the book's title, one page of the
--  chapter, and the page number underneath.  Tapping the top band opens a
--  menu over the page (the way to the Library, the table of contents and
--  Settings); the left
--  third of the page turns back, the rest forward.
--
--  The page's text is in the reading face F; the status bar, the page
--  number, messages and the menu in the interface face UI.
package Reader_View
  with SPARK_Mode => On
is
   Margin_X  : constant := 26;
   Text_Top  : constant := Status_Bar.Height + 16;
   Footer    : constant := 36;
   Col_Width : constant := Mono_Frame.Width - 2 * Margin_X;
   Area_Height : constant := Mono_Frame.Height - Text_Top - Footer;

   --  Justify full lines (not a paragraph's last line), unless that would
   --  stretch a space beyond Max_Stretch times its width.  A line set
   --  tighter than its natural width (Page_Layout.Shrink_Of) is always
   --  drawn at the column's width.  Needs
   --  hyphenation: without it, ~40 characters a line leave justified text
   --  full of holes (German especially).
   Justify     : constant Boolean := True;
   Max_Stretch : constant := 3;

   --  Where an image goes on the page: its line's text ("H W src",
   --  Text (First .. Last)) and the band of the screen it is drawn in.
   --  The reader draws it (Image_Draw): its bits are not in the text.
   type Image_Place is record
      First  : Positive := 1;
      Last   : Natural := 0;
      Top    : Natural := 0;
      Height : Natural := 0;
   end record;
   Max_Images : constant := 16;
   type Image_Places is array (1 .. Max_Images) of Image_Place;

   --  Draw the page of Text starting at Start, set in W.  Page and Pages
   --  number it within the chapter.  With Grey, the book's text is anti-aliased: its
   --  grey pixels are marked in Masks (the rest of the screen is black and
   --  white); Masks is cleared either way.
   --  Headings are drawn emboldened (each glyph twice, a pixel apart) and
   --  not justified; code blocks in Code_F (F when there is no code face),
   --  each character on its own cell of G.Code_Adv.  The page's images are
   --  left blank, their places in Images (1 .. Image_Count).
   procedure Draw_Page
     (Fr    : out Mono_Frame.Frame;
      Masks : out Mono_Frame.Grey_Masks;
      Grey  : Boolean;
      UI    : Truetype.Font;
      F     : Truetype.Font;
      Code_F : Truetype.Font;
      T     : Text_Metrics.Table;
      G     : Page_Layout.Geometry;
      Text  : String;
      Start : Positive;
      W     : in out Page_Layout.Workspace;
      Title : String;
      Batt  : Status_Bar.Battery;
      Page, Pages : Natural;
      Images      : out Image_Places;
      Image_Count : out Natural)
     with Pre  => Text'First = 1 and then Text'Last < Positive'Last
                  and then Start <= Text'Last
                  and then Text_Metrics.Size (T) <= Page_Layout.Max_Size
                  and then Title'Last < Positive'Last - 3,
          Post => Image_Count <= Max_Images
                  and then (for all K in 1 .. Image_Count => Images (K).Last <= Text'Last);

   --  A page with only Message on it (a chapter that could not be read).
   procedure Draw_Message
     (Fr      : out Mono_Frame.Frame;
      UI      : Truetype.Font;
      Title   : String;
      Batt    : Status_Bar.Battery;
      Message : String)
     with Pre => Title'Last < Positive'Last - 3
                 and then Message'Last < Positive'Last;

   type Zone is (Menu, Back, Forward);

   --  What a tap at portrait (X, Y) on a page means.
   function Zone_At (X, Y : Integer) return Zone;

   --  The menu, drawn over whatever is on Fr below the status bar: where
   --  the reader is in the book, and Library, Contents (when the book has
   --  a table of contents) and Settings buttons.
   procedure Draw_Menu
     (Fr                : in out Mono_Frame.Frame;
      UI                : Truetype.Font;
      Chapter, Chapters : Natural;
      Page, Pages       : Natural;
      Has_Contents      : Boolean);

   type Menu_Choice is (Library, Contents, Settings, Close);

   --  What a tap at portrait (X, Y) on the menu means, with Has_Contents
   --  as for Draw_Menu.
   function Menu_At
     (X, Y : Integer; Has_Contents : Boolean) return Menu_Choice;

end Reader_View;
