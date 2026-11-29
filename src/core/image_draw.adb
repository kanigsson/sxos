package body Image_Draw
  with SPARK_Mode => On
is

   procedure Header
     (Data   : String;
      W, H   : out Natural;
      Pixels : out Natural;
      Ok     : out Boolean)
   is
      P      : Natural;
      Maxval : Natural;

      function Is_White (B : Character) return Boolean is
        (B in ' ' | ASCII.HT | ASCII.LF | ASCII.CR);

      --  Skip white space and comments, then read a number of at most five
      --  digits.  Reject missing or longer numbers.
      procedure Number (N : out Natural; Good : out Boolean)
        with Pre => Data'Last < Natural'Last - 1
                    and then P in Data'First .. Data'Last + 1,
             Post => P in P'Old .. Data'Last + 1
      is
         Digits_Read : Natural := 0;
      begin
         while P <= Data'Last loop
            pragma Loop_Invariant (P in P'Loop_Entry .. Data'Last);
            pragma Loop_Variant (Increases => P);
            if Is_White (Data (P)) then
               P := P + 1;
            elsif Data (P) = '#' then
               P := P + 1;
               while P <= Data'Last and then Data (P) /= ASCII.LF loop
                  pragma Loop_Invariant (P in P'Loop_Entry .. Data'Last);
                  pragma Loop_Variant (Increases => P);
                  P := P + 1;
               end loop;
            else
               exit;
            end if;
         end loop;
         N := 0;
         while P <= Data'Last and then Data (P) in '0' .. '9' loop
            pragma Loop_Invariant (P in P'Loop_Entry .. Data'Last);
            pragma Loop_Invariant (Digits_Read <= 5 and then N < 10**Digits_Read);
            pragma Loop_Variant (Increases => P);
            if Digits_Read = 5 then
               Good := False;
               return;
            end if;
            N := N * 10 + (Character'Pos (Data (P)) - Character'Pos ('0'));
            Digits_Read := Digits_Read + 1;
            P := P + 1;
         end loop;
         Good := Digits_Read > 0;
      end Number;

      Good : Boolean;
   begin
      W := 0;
      H := 0;
      Pixels := 0;
      Ok := False;
      if Data'Length < 8 or else Data'Last >= Natural'Last - 1
        or else Data (Data'First) /= 'P'
        or else Data (Data'First + 1) /= '5'
      then
         return;
      end if;
      P := Data'First + 2;
      Number (W, Good);
      if not Good then
         return;
      end if;
      Number (H, Good);
      if not Good then
         return;
      end if;
      Number (Maxval, Good);
      if not Good or else Maxval not in 1 .. 255
        or else W not in 1 .. Max_Dim or else H not in 1 .. Max_Dim
        or else P > Data'Last or else not Is_White (Data (P))
      then
         return;
      end if;
      --  One white space character ends the header.
      Pixels := P + 1;
      Ok := Data'Last >= Pixels and then Data'Last - Pixels + 1 >= W * H;
   end Header;

   procedure Draw
     (Fr     : in out Mono_Frame.Frame;
      Masks  : in out Mono_Frame.Grey_Masks;
      Grey   : Boolean;
      Data   : String;
      Left, Width, Top, Max_H : Natural;
      Ok     : out Boolean)
   is
      W, H, Pixels : Natural;
      Cols, Rows   : Natural;
      X0, Margin   : Natural;
      --  The previous row's quantization errors. Before replacing an entry,
      --  save it for the pixel to the right. The extra entry supplies zero error at the right edge.
      subtype Error_Value is Integer range -510 .. 510;
      Errors : array (0 .. Mono_Frame.Width) of Error_Value := (others => 0);
      Above_Left, West : Error_Value;
      Ink, Want : Integer;
      Level : Natural;
   begin
      Header (Data, W, H, Pixels, Ok);
      if not Ok then
         return;
      end if;
      Margin := (if Width > W then (Width - W) / 2 else 0);
      if Top >= Mono_Frame.Height or else Left >= Mono_Frame.Width
        or else Margin >= Mono_Frame.Width - Left
      then
         return;
      end if;
      X0 := Left + Margin;
      Cols := Natural'Min (W, Mono_Frame.Width);
      Rows := Natural'Min (H, Natural'Min (Max_H, Mono_Frame.Height - Top));
      for Y in 0 .. Rows - 1 loop
         Above_Left := 0;
         West := 0;
         for X in 0 .. Cols - 1 loop
            --  Floyd-Steinberg weights from the west and the three pixels above.
            Ink := 255 - Character'Pos (Data (Pixels + Y * W + X))
              + (7 * West + Above_Left + 5 * Errors (X) + 3 * Errors (X + 1)) / 16;
            Ink := Integer'Max (-255, Integer'Min (510, Ink));
            if Grey then
               Level := Natural (Integer'Max (0, Integer'Min (3, (Ink + 42) / 85)));
               Want := Level * 85;
            else
               Level := (if Ink >= 128 then 3 else 0);
               Want := Level * 85;
            end if;
            Above_Left := Errors (X);
            West := Ink - Want;
            Errors (X) := West;
            if Level > 0 then
               declare
                  PX : constant Integer := X0 + X;
                  PY : constant Integer := Top + Y;
               begin
                  Mono_Frame.Plot (Fr, PX, PY, True);
                  if Level < 3 then
                     Mono_Frame.Plot (Masks.Grey, PX, PY, True);
                     Mono_Frame.Plot (Masks.Dark, PX, PY, Level = 2);
                  end if;
               end;
            end if;
         end loop;
      end loop;
   end Draw;

end Image_Draw;
