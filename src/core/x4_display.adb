with Interfaces; use Interfaces;
with Display_IO; use Display_IO;

package body X4_Display with SPARK_Mode => On is
   Bytes_Per_Row : constant := Mono_Frame.Bytes_Per_Row;
   Frame_Size : constant := Mono_Frame.Frame_Size;
   subtype White_Row_Buffer is Mono_Frame.Byte_Array (0 .. Bytes_Per_Row - 1);
   White_Row : constant White_Row_Buffer := (others => 16#FF#);
   Controller_Variant : Byte := 16#FF#;

   --  LUT_VER values of the X4 Pro's UC8279 glass, as the FreeInk SDK
   --  (verIdIsUc8279) and the stock firmware know them: 0x02/0x03 QY glass,
   --  0x67..0x69 ZHX.
   function Is_UC8279 return Boolean is
     (Controller_Variant in 16#02# | 16#03# | 16#67# .. 16#69#);
   function Is_QY return Boolean is (Controller_Variant in 16#02# | 16#03#);

   --  UC8279 gate geometry: 600 gates addressed, the 480 visible ones start
   --  at gate 120.
   Gate_Offset    : constant := 120;
   Visible_Rows   : constant := Mono_Frame.Panel_Height;
   Addressed_Rows : constant := 600;

   --  UC8279 state: whether the charge pumps are on (stock keeps the panel
   --  powered between refreshes and never sends a second PON), whether DTM1
   --  holds the frame on the glass, and the fast updates since the last
   --  GC-waveform refresh.
   Powered      : Boolean := False;
   Old_Valid    : Boolean := False;
   Fast_Streak  : Natural range 0 .. Fast_Updates_Per_Clean := 0;

   --  Grey: whether a grey refresh has run since the controller was
   --  initialised (the transition waveform needs one first, as in FreeInk),
   --  and whether the glass shows a grey screen now.
   Grey_Seen    : Boolean := False;
   Grey_Shown   : Boolean := False;

   --  Stream a 1 bpp frame into a UC8279 RAM plane (DTM1 = old, DTM2 = new):
   --  the panel scans 600 gates with the 480 visible ones starting at 120, so
   --  the frame is framed by white padding rows.  Invert sends the complement
   --  of the frame (the old plane of a Clean refresh).  CS stays asserted
   --  across the whole plane, as the OEM driver does.
   procedure Stream_Plane
     (Code : Byte; Frame : Mono_Frame.Frame; Invert : Boolean := False)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
      Offset  : Natural := 0;
      Row     : White_Row_Buffer;
   begin
      Command (Code);
      Begin_Data;
      for R in 1 .. Gate_Offset loop
         pragma Loop_Invariant (Initialized and then Selected);
         Send_Selected (White_Row);
      end loop;
      if Invert then
         while Offset < Frame_Size loop
            pragma Loop_Invariant (Initialized and then Selected);
            pragma Loop_Invariant (Offset mod Bytes_Per_Row = 0);
            for I in Row'Range loop
               Row (I) := not Frame (Offset + I);
            end loop;
            Send_Selected (Row);
            Offset := Offset + Bytes_Per_Row;
         end loop;
      else
         while Offset < Frame_Size loop
            pragma Loop_Invariant (Initialized and then Selected);
            declare
               Count : constant Positive :=
                 Positive'Min (Transfer_Max, Frame_Size - Offset);
            begin
               Send_Selected (Frame (Offset .. Offset + Count - 1));
               Offset := Offset + Count;
            end;
         end loop;
      end if;
      --  The visible rows end at the last addressed gate: no trailing padding.
      pragma Assert (Gate_Offset + Visible_Rows = Addressed_Rows);
      End_Data;
   end Stream_Plane;

   --  Stream one of the two planes of a grey refresh (FreeInk's absolute
   --  planes, Uc8279X4Driver copyGrayscaleLsb/Msb, sent inverted).  With
   --  base B (1 white), and the masks' marks as 1 bits (L dark, M any grey):
   --
   --     plane 0 (DTM1) = not (B or L)
   --     plane 1 (DTM2) = not ((B or L) xor M)
   --
   --  which gives each pixel a code of its own: white (0, 0), black (1, 1),
   --  dark grey (0, 1), light grey (1, 0).  A mask frame has 0 bits where it
   --  marks, as a Frame is black where it is 0.
   procedure Stream_Grey_Plane
     (Code  : Byte;
      Frame : Mono_Frame.Frame;
      Masks : Mono_Frame.Grey_Masks;
      Second : Boolean)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
      Offset  : Natural := 0;
      Row     : White_Row_Buffer;
      P0      : Byte;
   begin
      Command (Code);
      Begin_Data;
      for R in 1 .. Gate_Offset loop
         pragma Loop_Invariant (Initialized and then Selected);
         Send_Selected (White_Row);
      end loop;
      while Offset < Frame_Size loop
         pragma Loop_Invariant (Initialized and then Selected);
         pragma Loop_Invariant (Offset mod Bytes_Per_Row = 0);
         for I in Row'Range loop
            P0 := Frame (Offset + I) or not Masks.Dark (Offset + I);
            Row (I) :=
              (if Second then not (P0 xor not Masks.Grey (Offset + I))
               else not P0);
         end loop;
         Send_Selected (Row);
         Offset := Offset + Bytes_Per_Row;
      end loop;
      End_Data;
   end Stream_Grey_Plane;

   --  Fill a RAM plane white over all addressed gates.
   procedure Fill_Plane_White (Code : Byte)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      Command (Code);
      Begin_Data;
      for R in 1 .. Addressed_Rows loop
         pragma Loop_Invariant (Initialized and then Selected);
         Send_Selected (White_Row);
      end loop;
      End_Data;
   end Fill_Plane_White;

   procedure Initialize_UC8279
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      Reset_Panel (50, 30);

      Command (16#00#); -- panel setting, REG=1 (UC external LUT profile)
      Data_Byte (16#37#);
      Data_Byte (16#4D#);
      Command (16#61#); -- X4 Pro UC8279 addresses 800x600, 480 gates visible
      Data_Byte (16#03#);
      Data_Byte (16#20#);
      Data_Byte (16#02#);
      Data_Byte (16#58#);
      Command (16#65#); -- gate/source start offsets
      Data_Byte (16#00#);
      Data_Byte (16#00#);
      Data_Byte (16#00#);
      Data_Byte (16#00#);
      Command (16#03#); -- power-off sequence setting
      Data_Byte (16#20#);
      Command (16#30#); -- X4 Pro PLL
      Data_Byte (16#0E#);
      Command (16#E1#); -- gate scan
      Data_Byte (16#02#);
      Powered := False;
      Old_Valid := False;
      Grey_Seen := False;
      Grey_Shown := False;
   end Initialize_UC8279;

   --  UC8279 refresh, following the FreeInk SDK's hardware-validated X4 Pro
   --  driver (Uc8279X4Driver: displayStart / startBwRefresh / displayFinish),
   --  which replays the stock firmware's trigger order.
   --
   --  Full and Clean run the OTP GC waveform; they differ in the old plane:
   --  Full starts from white, Clean from the complement of the target so that
   --  every pixel (the white background too) is driven through a transition,
   --  scrubbing parked ghost charge.  Fast is the DU waveform inside a
   --  full-screen partial window (PTIN + PTL: without the window DU scans but
   --  develops nothing), diffing against the old plane, which after every
   --  refresh holds the frame just shown.
   procedure Show_UC8279 (Frame : Mono_Frame.Frame; Kind : Refresh_Kind)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
      Fast       : constant Boolean := Kind = Fast_Update;
      Y_Start    : constant := Gate_Offset;
      Y_End      : constant := Gate_Offset + Visible_Rows - 1;
      X_End      : constant := Mono_Frame.Panel_Width - 1;
   begin
      Stream_Plane (16#13#, Frame);  --  DTM2: new image
      case Kind is
         when Full        => Fill_Plane_White (16#10#);
         when Clean       => Stream_Plane (16#10#, Frame, Invert => True);
         when Fast_Update => null;  --  DTM1 already holds the shown frame
      end case;

      Command (16#50#); -- CDI: 0x97 for GC, 0xD7 for the windowed DU
      Data_Byte (if Fast then 16#D7# else 16#97#);
      Command (16#E0#); -- CCSET
      Data_Byte (16#02#);
      Command (16#E5#); -- forced temperature: selects GC (0x1E) or DU (0x5A)
      Data_Byte (if Fast then 16#5A# else 16#1E#);
      if Fast then
         Command (16#03#); -- PFS, as stock re-sends it for a partial
         Data_Byte (16#20#);
         Command (16#E1#); -- gate scan
         Data_Byte (16#02#);
      end if;

      if not Powered then
         Command (16#04#); -- power on, wait for idle
         Wait_UC_Idle;
         Powered := True;
      end if;

      if Fast then
         Command (16#91#); -- PTIN
         Command (16#90#); -- PTL: the whole visible area, in gate coordinates
         Data_Byte (16#00#);
         Data_Byte (16#00#);
         Data_Byte (Byte (X_End / 256));
         Data_Byte (Byte (X_End mod 256) or 16#07#);
         Data_Byte (Byte (Y_Start / 256));
         Data_Byte (Byte (Y_Start mod 256));
         Data_Byte (Byte (Y_End / 256));
         Data_Byte (Byte (Y_End mod 256));
         Data_Byte (16#01#);
      end if;

      Command (16#00#); -- after PON, re-latch the panel setting with REG=0 (OTP)
      Data_Byte (16#17#);
      Data_Byte (16#4D#);
      Command (16#12#); -- display refresh

      --  The UC8279 asserts BUSY_N low after starting. Wait for that edge,
      --  then wait until it returns high when the waveform is complete.
      Wait_Refresh;
      if Fast then
         Command (16#92#); -- PTOUT
      end if;

      --  The old plane becomes the frame now on the glass, for the next DU.
      Stream_Plane (16#10#, Frame);
   end Show_UC8279;

   --  Waveform tables for the external-LUT (REG=1) refreshes, from the
   --  FreeInk SDK's Uc8279X4Driver (MIT), which took them from the stock
   --  firmware.  One table per register 0x20 (VCOM), 0x21 (WW), 0x22 (BW),
   --  0x23 (WB), 0x24 (BB); the rest of each table is zero.
   type Lut_Head is array (0 .. 13) of Byte;
   type Lut_Bank is array (0 .. 4) of Lut_Head;

   --  The anti-aliasing bank for LUT_VER 0x68 (stock's "ZHX" bank; 0x02 and
   --  0x03 have a "QY" bank that differs in one byte per table), sent as
   --  49-byte tables.  0x22 and 0x23 are the same: both greys look alike.
   Grey_Lut : constant Lut_Bank :=
     ((16#01#, 16#02#, 16#03#, 16#01#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#03#, 16#41#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#83#, 16#01#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#83#, 16#01#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#03#, 16#81#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#));
   --  The QY bank (LUT_VER 0x02 and 0x03): the ZHX bank with byte 2 of each
   --  table one frame shorter (FreeInk's kXtfAa02).
   Grey_Lut_QY : constant Lut_Bank :=
     ((16#01#, 16#02#, 16#02#, 16#01#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#02#, 16#41#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#82#, 16#01#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#82#, 16#01#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#02#, 16#02#, 16#81#, 16#01#, 16#01#, 16#01#,
       16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#01#, 16#01#));
   Grey_Lut_Length : constant := 49;

   --  Stock's non-flashing transition from the screen in DTM1 to the one
   --  in DTM2 ("UC8279_aa_prebw_mid"), sent as 42-byte tables.
   Transition_Lut : constant Lut_Bank :=
     ((16#01#, 16#06#, 16#01#, 16#06#, 16#06#, 16#01#, 16#01#,
       16#01#, 16#02#, 16#04#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#06#, 16#81#, 16#06#, 16#06#, 16#01#, 16#01#,
       16#01#, 16#02#, 16#04#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#86#, 16#81#, 16#86#, 16#86#, 16#01#, 16#01#,
       16#01#, 16#82#, 16#84#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#46#, 16#41#, 16#46#, 16#46#, 16#01#, 16#01#,
       16#01#, 16#42#, 16#44#, 16#00#, 16#00#, 16#01#, 16#01#),
      (16#01#, 16#06#, 16#01#, 16#06#, 16#06#, 16#01#, 16#01#,
       16#01#, 16#02#, 16#44#, 16#00#, 16#00#, 16#01#, 16#01#));
   Transition_Lut_Length : constant := 42;

   procedure Send_Luts (Bank : Lut_Bank; Length : Positive)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      for T in Bank'Range loop
         pragma Loop_Invariant (Initialized and then not Selected);
         Command (Byte (16#20# + T));
         for I in 0 .. Length - 1 loop
            pragma Loop_Invariant (Initialized and then not Selected);
            Data_Byte (if I <= Lut_Head'Last then Bank (T) (I) else 0);
         end loop;
      end loop;
   end Send_Luts;

   procedure Power_On
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      if not Powered then
         Command (16#04#);
         Wait_UC_Idle;
         Powered := True;
      end if;
   end Power_On;

   --  Start the refresh and wait for it: BUSY_N goes low once it starts
   --  and high again when the waveform is done.
   procedure Refresh_And_Wait
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      Command (16#12#);
      Wait_Refresh;
   end Refresh_And_Wait;

   --  The partial window over the whole visible area (PTIN + PTL).
   procedure Whole_Window
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
      Y_Start : constant := Gate_Offset;
      Y_End   : constant := Gate_Offset + Visible_Rows - 1;
      X_End   : constant := Mono_Frame.Panel_Width - 1;
   begin
      Command (16#91#);
      Command (16#90#);
      Data_Byte (16#00#);
      Data_Byte (16#00#);
      Data_Byte (Byte (X_End / 256));
      Data_Byte (Byte (X_End mod 256) or 16#07#);
      Data_Byte (Byte (Y_Start / 256));
      Data_Byte (Byte (Y_Start mod 256));
      Data_Byte (Byte (Y_End / 256));
      Data_Byte (Byte (Y_End mod 256));
      Data_Byte (16#01#);
   end Whole_Window;

   --  Go from the screen on the glass (in DTM1) to Frame without a flash:
   --  FreeInk's transitionGrayscaleBase / runGrayscalePrecondition, stock's
   --  byte order.  Needs a grey refresh to have run (Grey_Seen) and DTM1 to
   --  hold what is on the glass (Old_Valid).
   procedure Transition_UC8279 (Frame : Mono_Frame.Frame)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      Wait_UC_Idle;
      Stream_Plane (16#13#, Frame);
      Whole_Window;
      Command (16#00#); -- panel setting, REG=1: the tables below
      Data_Byte (16#37#);
      Data_Byte (16#4D#);
      Command (16#03#); -- PFS
      Data_Byte (16#20#);
      Command (16#E1#); -- gate scan
      Data_Byte (16#02#);
      Command (16#50#); -- CDI
      Data_Byte (16#D7#);
      Command (16#E0#); -- CCSET
      Data_Byte (16#02#);
      Command (16#E5#); -- forced temperature, as for DU
      Data_Byte (16#5A#);
      Send_Luts (Transition_Lut, Transition_Lut_Length);
      Power_On;
      Refresh_And_Wait;
      Command (16#92#); -- PTOUT
      Stream_Plane (16#10#, Frame);
   end Transition_UC8279;

   --  The grey pass over a base already on the glass (FreeInk's
   --  copyGrayscaleLsb/Msb and displayGray): the planes, the anti-aliasing
   --  tables, CDI, PON, the panel setting again after PON, refresh.  Then
   --  both planes get the base back, so the next refresh diffs against it.
   procedure Grey_Pass_UC8279
     (Frame : Mono_Frame.Frame; Masks : Mono_Frame.Grey_Masks)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
   begin
      Wait_UC_Idle;
      Stream_Grey_Plane (16#10#, Frame, Masks, Second => False);
      Stream_Grey_Plane (16#13#, Frame, Masks, Second => True);
      Command (16#00#); -- panel setting, REG=1: external tables
      Data_Byte (16#37#);
      Data_Byte (16#4D#);
      Send_Luts ((if Is_QY then Grey_Lut_QY else Grey_Lut), Grey_Lut_Length);
      Command (16#50#); -- CDI, constant on every grey refresh
      Data_Byte (16#97#);
      Power_On;
      Command (16#00#); -- re-latched after PON
      Data_Byte (16#37#);
      Data_Byte (16#4D#);
      Refresh_And_Wait;
      Stream_Plane (16#10#, Frame);
      Stream_Plane (16#13#, Frame);
   end Grey_Pass_UC8279;

   procedure Initialize is
   begin
      Display_IO.Initialize (Controller_Variant);

      if Is_UC8279 then
         Log (if Is_QY then "[x4] using X4 Pro UC8279 waveform, QY glass"
              else "[x4] using X4 Pro UC8279 waveform, ZHX glass");
         Initialize_UC8279;
      else
         Log ("[x4] using SSD1677-compatible X4 waveform");
         --  Hardware reset and the X4 Pro SSD1677 production initialization.
         Reset_Panel (10, 10);

         Command (16#12#); -- software reset
         Pause (10); -- fixed settle required by X4 Pro
         Wait_Ready;

         Command (16#18#); -- internal temperature sensor
         Data_Byte (16#80#);
         Command (16#0C#); -- SSD1677 booster soft-start
         Data_Byte (16#AE#);
         Data_Byte (16#C7#);
         Data_Byte (16#C3#);
         Data_Byte (16#C0#);
         Data_Byte (16#80#);
         Command (16#01#); -- 480 gate rows, X4 scan direction
         Data_Byte (16#DF#);
         Data_Byte (16#01#);
         Data_Byte (16#02#);
         Command (16#3C#); -- initial border waveform
         Data_Byte (16#80#);

         Command (16#11#); -- X increment, Y decrement
         Data_Byte (16#01#);
         Command (16#44#); -- X RAM address range: 0 .. 799
         Data_Byte (16#00#);
         Data_Byte (16#00#);
         Data_Byte (16#1F#);
         Data_Byte (16#03#);
         Command (16#45#); -- Y RAM address range: 0 .. 479 (gate scan is reversed)
         Data_Byte (16#DF#);
         Data_Byte (16#01#);
         Data_Byte (16#00#);
         Data_Byte (16#00#);
         Command (16#4E#); -- X RAM counter
         Data_Byte (16#00#);
         Data_Byte (16#00#);
         Command (16#4F#); -- Y RAM counter starts at the final gate row
         Data_Byte (16#DF#);
         Data_Byte (16#01#);
      end if;
   end Initialize;

   --  The UC8279 refresh for Kind, upgraded as the spec says; a fast
   --  update after a grey screen, or under a grey one when a grey refresh
   --  has run before, is the non-flashing transition.  Before_Grey: a grey
   --  pass follows.
   procedure Show_Base_UC8279
     (Frame : Mono_Frame.Frame; Kind : Refresh_Kind; Before_Grey : Boolean)
     with Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected
   is
      Mode : Refresh_Kind := Kind;
      Transition : Boolean;
   begin
      Start_Timer;
      if Mode = Fast_Update then
         if not Old_Valid then
            Mode := Full;
         elsif Fast_Streak >= Fast_Updates_Per_Clean then
            Mode := Clean;
         end if;
      end if;
      Transition := Mode = Fast_Update and then Old_Valid and then Grey_Seen
        and then (Grey_Shown or else Before_Grey);
      if Transition then
         Transition_UC8279 (Frame);
      else
         Show_UC8279 (Frame, Mode);
      end if;
      Old_Valid := True;
      Fast_Streak := (if Mode = Fast_Update then Fast_Streak + 1 else 0);
      Report_Time (if Transition then "TRANSITION" else Mode'Image);
   end Show_Base_UC8279;

   procedure Show_Grey
     (Frame : Mono_Frame.Frame;
      Masks : Mono_Frame.Grey_Masks;
      Kind  : Refresh_Kind := Fast_Update)
   is
   begin
      if not Is_UC8279 then
         Show (Frame, Kind);
         return;
      end if;
      Show_Base_UC8279 (Frame, Kind, Before_Grey => True);
      Start_Timer;
      Grey_Pass_UC8279 (Frame, Masks);
      Grey_Seen := True;
      Grey_Shown := True;
      Report_Time ("GREY");
   end Show_Grey;

   procedure Show (Frame : Mono_Frame.Frame; Kind : Refresh_Kind := Fast_Update) is
      Offset : Natural := 0;
   begin
      if Is_UC8279 then
         Show_Base_UC8279 (Frame, Kind, Before_Grey => False);
         Grey_Shown := False;
         return;
      end if;

      Command (16#24#); -- write the 1-bpp black/white RAM

      while Offset < Frame_Size loop
         pragma Loop_Invariant (Initialized and then not Selected);
         declare
            Count : constant Positive := Positive'Min (Transfer_Max, Frame_Size - Offset);
         begin
            Begin_Data;
            Send_Selected (Frame (Offset .. Offset + Count - 1));
            End_Data;
            Offset := Offset + Count;
         end;
      end loop;

      --  X4 Pro stock full B/W activation (plain internal OTP waveform).
      Command (16#21#); -- bypass the red plane
      Data_Byte (16#40#);
      Command (16#3C#);
      Data_Byte (16#C0#);
      Command (16#22#);
      Data_Byte (16#F7#);
      Command (16#20#);
      Wait_Ready (Timeout_Ms => 15_000);
   end Show;

   procedure Sleep is
   begin
      if Is_UC8279 then
         if Powered then
            Command (16#02#); -- power off (charge pumps), wait for idle
            Pause (5);
            Wait_UC_Idle;
            Powered := False;
         end if;
         Command (16#07#); -- deep sleep, with the check code
         Data_Byte (16#A5#);
         Grey_Shown := False;
      else
         Command (16#10#); -- SSD1677 deep sleep mode 1 (RAM kept)
         Data_Byte (16#01#);
      end if;
      Old_Valid := False;
      Log ("[x4] panel asleep");
   end Sleep;
end X4_Display;
