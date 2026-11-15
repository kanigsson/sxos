with Touch_IO;

--  Xteink X4 Pro GT911 capacitive touch digitizer on the shared I2C bus.
package X4_Touch
  with SPARK_Mode => On, Abstract_State => State, Initializes => State
is
   --  Power, reset and probe. An absent controller makes polling a no-op.
   procedure Initialize (Present : out Boolean)
     with Pre => not Touch_IO.Selected, Post => not Touch_IO.Selected;

   --  Exactly one event per press. Fresh Home reports suppress contacts;
   --  failed/stale reports preserve the previous edge state. Coordinates
   --  are clamped to the portrait screen's bounds.
   procedure Read_Contact (X, Y : out Natural; Contact, Home : out Boolean)
     with Pre => not Touch_IO.Selected,
          Post => not Touch_IO.Selected and then X <= 479 and then Y <= 799
                  and then not (Contact and Home);
end X4_Touch;
