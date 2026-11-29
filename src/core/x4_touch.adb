with Bytes;

package body X4_Touch
  with SPARK_Mode => On,
       Refined_State => (State => (Address, Touching, Home_Down))
is
   use type Bytes.Byte;
   Address : Bytes.Byte range 0 .. 127 := 0;
   Touching : Boolean := False;
   Home_Down : Boolean := False;

   function Contact_Held return Boolean is (Touching);
   function Home_Held return Boolean is (Home_Down);

   procedure Find_Controller (Addr : out Bytes.Byte)
     with Pre => not Touch_IO.Selected,
          Post => not Touch_IO.Selected and then Addr <= 127
   is
      OK : Boolean;
   begin
      --  INT low selects 0x5D, high 0x14. Probe both after each reset.
      for Int_Level in Boolean loop
         Touch_IO.Reset (Int_Level);
         Touch_IO.Probe (16#5D#, OK);
         if OK then
            Addr := 16#5D#;
            return;
         end if;
         Touch_IO.Probe (16#14#, OK);
         if OK then
            Addr := 16#14#;
            return;
         end if;
      end loop;
      Addr := 0;
   end Find_Controller;

   procedure Initialize (Present : out Boolean) is
   begin
      Touch_IO.Configure;
      Find_Controller (Address);
      Touching := False;
      Home_Down := False;
      Present := Address /= 0;
      Touch_IO.Log_Found (Address);
   end Initialize;

   procedure Read_Contact (X, Y : out Natural; Contact, Home : out Boolean) is
      OK, Points_OK : Boolean;
      Status : Bytes.Byte;
      Data : Touch_IO.Point_Bytes;
      Contacts : Natural;
   begin
      X := 0;
      Y := 0;
      Contact := False;
      Home := False;
      if Address = 0 then
         return;
      end if;
      Touch_IO.Begin_Report;
      Touch_IO.Read_Status (Address, Status, OK);
      if not OK or else (Status and 16#80#) = 0 then
         Touch_IO.End_Report;
         return;
      end if;
      if (Status and 16#10#) /= 0 then
         Home := not Home_Down;
         Home_Down := True;
         Touch_IO.Acknowledge (Address);
         Touch_IO.End_Report;
         return;
      end if;
      Home_Down := False;
      Contacts := Natural (Status and 16#0F#);
      if Contacts > 0 then
         Touch_IO.Read_Point (Address, Data, Points_OK);
      else
         Points_OK := False;
      end if;
      Touch_IO.Acknowledge (Address);
      Touch_IO.End_Report;
      if Contacts = 0 then
         Touching := False;
         return;
      end if;
      if not Points_OK or else Touching then
         return;
      end if;
      --  The digitizer reports the same portrait axes as the display.
      X := Natural'Min (Natural (Data (0)) + 256 * Natural (Data (1)), 479);
      Y := Natural'Min (Natural (Data (2)) + 256 * Natural (Data (3)), 799);
      Touching := True;
      Contact := True;
   end Read_Contact;
end X4_Touch;
