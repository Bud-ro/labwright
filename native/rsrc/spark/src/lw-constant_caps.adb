with Lw.Rows; use Lw.Rows;

package body Lw.Constant_Caps is

   First_Cap : constant := 1024;
   Growth : constant := 2;
   Texts_Per_Constant : constant := 3;

   function Slot (T : Table_Id) return Big is (Table_Id'Pos (T));

   function Grown_Table (T : Table_Id) return Boolean is (T in T_Constant | T_Derived_Word | T_Derived_Text | T_Control);

   procedure Set_Joined (Derived_Texts : U64; Caps : in out Count_Slots) is
   begin
      Caps (Joined_Slot) := Derived_Texts + Texts_Per_Constant * Caps (Slot (T_Constant));
   end Set_Joined;

   procedure First_Caps (Derived_Texts : U64; Caps : out Count_Slots) is
   begin
      Caps := [others => 0];
      for T in Table_Id loop
         if Grown_Table (T) then
            Caps (Slot (T)) := First_Cap;
         end if;
      end loop;
      Set_Joined (Derived_Texts, Caps);
   end First_Caps;

   procedure Grow_Caps (Derived_Texts : U64; Caps : in out Count_Slots; Ok : out U32) is
   begin
      for T in Table_Id loop
         if Grown_Table (T) then
            Caps (Slot (T)) := Caps (Slot (T)) * Growth;
         end if;
      end loop;
      Set_Joined (Derived_Texts, Caps);
      Ok := (if Caps (Slot (T_Constant)) <= U32_Last / Growth then 1 else 0);
   end Grow_Caps;

end Lw.Constant_Caps;
