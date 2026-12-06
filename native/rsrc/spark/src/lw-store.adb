package body Lw.Store is

   function Load (Store : Byte_Array; Where : Region_Map; T : Stored; R : Big) return Row_Image is
      Image : Row_Image := Blank;
      Base  : constant Big := Row_At (Where, T, R);
   begin
      if R >= Cap (Where, T) or else Base < Store'First or else Base + Row_Size (T) - 1 > Store'Last then
         return Image;
      end if;
      for I in 0 .. Row_Size (T) - 1 loop
         Image (I) := Store (Base + I);
      end loop;
      return Image;
   end Load;

   procedure Save (Store : in out Byte_Array; Where : Region_Map; T : Stored; R : Big; Image : Row_Image) is
      Base : constant Big := Row_At (Where, T, R);
   begin
      if R >= Cap (Where, T) or else Base < Store'First or else Base + Row_Size (T) - 1 > Store'Last then
         return;
      end if;
      for I in 0 .. Row_Size (T) - 1 loop
         Store (Base + I) := Image (I);
      end loop;
   end Save;

   procedure Append (Store : in out Byte_Array; Where : in out Region_Map; T : Stored; Image : Row_Image; Ok : out Boolean) is
      E : Extent_Of := Where (T);
   begin
      Ok := E.Count < E.Cap;
      if Ok then
         Save (Store, Where, T, E.Count, Image);
         E.Count := E.Count + 1;
         Where (T) := E;
      end if;
   end Append;

   procedure Truncate (Where : in out Region_Map; T : Stored; To : Big) is
   begin
      Where (T).Count := To;
   end Truncate;

   function Extent_From (W : U32_Array; T : Stored) return Extent_Of is
     ((First => Big (W (Slot (T, Region))), Cap => Big (W (Slot (T, Capacity))), Count => Big (W (Slot (T, Filled))),
       Stop  => Big (W (Slot (T, Region))) + Big (W (Slot (T, Capacity))) * Row_Size (T)))
   with Pre => W'First = 0 and then W'Length >= Where_Len;

   procedure From_Words (W : U32_Array; Room : Big; Where : out Region_Map; Ok : out Boolean) is
   begin
      Ok := False;
      if (for all T in Stored => Placed (Room, Extent_From (W, T))) then
         Ok := True;
         Where := [for T in Stored => Extent_From (W, T)];
         pragma Assert (for all T in Stored => Where (T) = Extent_From (W, T));
      else
         Where := [others => (First => 0, Cap => 0, Count => 0, Stop => 0)];
      end if;
   end From_Words;

   procedure Counts_To_Words (Where : Region_Map; W : in out U32_Array) is
   begin
      for T in Stored loop
         W (Slot (T, Filled)) := U32 (Where (T).Count);
      end loop;
   end Counts_To_Words;

end Lw.Store;
