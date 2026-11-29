with Ada.Text_IO;
with Cache_Test_Fonts;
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
   end Check_Layout;
begin
   Check_Layout;
   Check_Image_Text;
   Ada.Text_IO.Put_Line ("reader feature boundaries passed");
end Reader_Features_Check;
