with Ada.Text_IO;
with Cache_Test_Fonts;
with Image_Draw;
with Mono_Frame;
with Page_Layout;
with Text_Metrics;
with Truetype;
with Xhtml_Text;

procedure Reader_Features_Check is
   procedure Check_Image_Text is
      Tag : constant String := "<img height='2' width='10' src='a.pgm'/>";
      Expected : constant String := Xhtml_Text.Image_Mark & "2 10 a.pgm";
      Text : String (1 .. Expected'Length);
      Last : Natural;
   begin
      Xhtml_Text.Convert (Tag, Text, Last);
      pragma Assert (Text (1 .. Last) = Expected);
   end Check_Image_Text;

   procedure Check_Picture is
      PGM : constant String := "P5" & ASCII.LF & "# comment" & ASCII.LF
        & "2 1" & ASCII.LF & "255" & ASCII.LF & ASCII.NUL & Character'Val (255);
      Data : constant String (17 .. 16 + PGM'Length) := PGM;
      Fr : Mono_Frame.Frame;
      Masks : Mono_Frame.Grey_Masks;
      W, H, Pixels : Natural;
      Ok : Boolean;
   begin
      Image_Draw.Header (Data, W, H, Pixels, Ok);
      pragma Assert (Ok and then W = 2 and then H = 1 and then Pixels = Data'Last - 1);
      Image_Draw.Header (Data (Data'First .. Data'Last - 1), W, H, Pixels, Ok);
      pragma Assert (not Ok);
      Image_Draw.Header ("P5 000011 255 " & ASCII.NUL, W, H, Pixels, Ok);
      pragma Assert (not Ok);
      Mono_Frame.Clear (Fr);
      Mono_Frame.Clear (Masks);
      Image_Draw.Draw (Fr, Masks, False, Data, Natural'Last, Natural'Last, 0, 1, Ok);
      pragma Assert (Ok and then not Mono_Frame.Is_Black (Fr, 0, 0));
      Image_Draw.Draw (Fr, Masks, False, Data, 0, 2, Natural'Last, 1, Ok);
      pragma Assert (Ok and then not Mono_Frame.Is_Black (Fr, 0, 0));
      Image_Draw.Draw (Fr, Masks, True, Data, Mono_Frame.Width - 1, 2, 0, 1, Ok);
      pragma Assert (Ok and then Mono_Frame.Is_Black (Fr, Mono_Frame.Width - 1, 0));
   end Check_Picture;

   --  Only the left two columns are visible. Errors from the third column
   --  still affect the second column on the following row.
   procedure Check_Clipped_Dither is
      Prefix : constant String := "P5 4 4 255 ";
      Samples : constant array (1 .. 16) of Natural :=
        (214, 111, 134, 203, 198, 127, 144, 164, 147, 62, 95, 89, 48, 118, 37, 182);
      Expected : constant array (Boolean) of String (1 .. 8) :=
        (False => "03030330", True => "02111232");
      Data : String (1 .. Prefix'Length + Samples'Length);
      Left : constant Natural := Mono_Frame.Width - 2;
      Fr : Mono_Frame.Frame;
      Masks : Mono_Frame.Grey_Masks;
      Ok : Boolean;
   begin
      Data (1 .. Prefix'Length) := Prefix;
      for I in Samples'Range loop
         Data (Prefix'Length + I) := Character'Val (Samples (I));
      end loop;
      for Grey in Boolean loop
         Mono_Frame.Clear (Fr);
         Mono_Frame.Clear (Masks);
         Image_Draw.Draw (Fr, Masks, Grey, Data, Left, 4, 0, 4, Ok);
         pragma Assert (Ok);
         for Y in 0 .. 3 loop
            for X in 0 .. 1 loop
               declare
                  Level : constant Character := Expected (Grey) (2 * Y + X + 1);
               begin
                  pragma Assert (Mono_Frame.Is_Black (Fr, Left + X, Y) = (Level /= '0'));
                  pragma Assert (Mono_Frame.Is_Black (Masks.Grey, Left + X, Y) = (Level in '1' .. '2'));
                  pragma Assert (Mono_Frame.Is_Black (Masks.Dark, Left + X, Y) = (Level = '2'));
               end;
            end loop;
         end loop;
      end loop;
   end Check_Clipped_Dither;

   procedure Check_Layout is
      Chapter : constant String := Xhtml_Text.Code_Mark & "ab" & Xhtml_Text.Code_Break
        & "x" & ASCII.LF & Xhtml_Text.Heading_Mark & "A";
      Picture : constant String := Xhtml_Text.Image_Mark & "99999 1 a.pgm";
      F : Truetype.Font;
      T : Text_Metrics.Table;
      G : constant Page_Layout.Geometry :=
        (Col_Width => 2, Area_Height => 3, Head_Gap => 1, others => <>);
      W : Page_Layout.Workspace;
      Count : Positive;
      Paragraphs : constant String := "aa" & ASCII.LF & "bb" & ASCII.LF & "cc";
      One_Line : constant Page_Layout.Geometry := (Col_Width => 80, others => <>);
      Starts : Page_Layout.Offset_Array (1 .. 3);
      Pages : Natural;
      Complete : Boolean;
      Ok : Boolean;
   begin
      Truetype.Open (Cache_Test_Fonts.Rectangle (600, 700), F, Ok);
      pragma Assert (Ok);
      Text_Metrics.Prepare (T, F, G.Size);
      Page_Layout.Page_Lines (T, F, G, Chapter, 1, W, Count);
      pragma Assert (Count = 2 and then W.Lines (1).Next = 5 and then W.Lines (2).Next = 7);
      Page_Layout.Page_Lines (T, F, G, Chapter, 7, W, Count);
      pragma Assert (Count = 1 and then W.Lines (1).Next = Chapter'Last + 1);
      W.Cached := False;
      Page_Layout.Page_Lines (T, F, G, Picture, 1, W, Count);
      pragma Assert (Count = 1 and then W.Lines (1).Height = G.Area_Height
                     and then W.Lines (1).Next = Picture'Last + 1);
      Page_Layout.Paginate (T, F, One_Line, "", W, Starts, Pages, Complete);
      pragma Assert (Complete and then Pages = 0);
      Page_Layout.Paginate (T, F, One_Line, Paragraphs, W, Starts, Pages, Complete);
      pragma Assert (Complete and then Pages = 3
                     and then Starts (1) = 1 and then Starts (2) = 4 and then Starts (3) = 7);
      for Offset in Paragraphs'Range loop
         pragma Assert (Page_Layout.Page_Of (Starts, Pages, Offset) = 1 + (Offset - 1) / 3);
      end loop;
      Page_Layout.Paginate
        (T, F, One_Line, Paragraphs, W, Starts (1 .. 2), Pages, Complete);
      pragma Assert (not Complete and then Pages = 2
                     and then Starts (1) = 1 and then Starts (2) = 4);
      pragma Assert (Page_Layout.Page_Of (Starts, Pages, 7) = 2
                     and then Page_Layout.Page_Of (Starts, Pages, Positive'Last) = 2);
   end Check_Layout;
begin
   Check_Layout;
   Check_Image_Text;
   Check_Picture;
   Check_Clipped_Dither;
   Ada.Text_IO.Put_Line ("reader feature boundaries passed");
end Reader_Features_Check;
