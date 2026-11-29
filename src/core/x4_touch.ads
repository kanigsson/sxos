with Touch_IO;

--  Xteink X4 Pro GT911 capacitive touch digitizer on the shared I2C bus.
package X4_Touch
  with SPARK_Mode => On, Abstract_State => State, Initializes => State
is
   --  The press states retained across polls for edge detection.
   function Contact_Held return Boolean with Ghost, Global => State;
   function Home_Held return Boolean with Ghost, Global => State;

   --  Power, reset and probe. An absent controller makes polling a no-op.
   procedure Initialize (Present : out Boolean)
     with Pre  => not Touch_IO.Selected,
          Post => not Touch_IO.Selected and then not Contact_Held and then not Home_Held;

   --  Exactly one event per press. Fresh Home reports suppress contacts;
   --  failed/stale reports preserve the previous edge state. Coordinates
   --  are clamped to the portrait screen's bounds.
   procedure Read_Contact (X, Y : out Natural; Contact, Home : out Boolean)
     with Pre => not Touch_IO.Selected,
          Post => Contact = (not Contact_Held'Old and Contact_Held)
                  and Home = (not Home_Held'Old and Home_Held)
                  and not Touch_IO.Selected and X <= 479 and Y <= 799
                  and not (Contact and Home)
                  and (if not Contact then X = 0 and Y = 0);
end X4_Touch;
