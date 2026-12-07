package body Lw.Link_Paths is

   Name_Kind     : constant U16 := 0;
   Path_Kind     : constant U16 := 1;
   Type_At       : constant := 0;
   Count_At      : constant := 2;
   Components_At : constant := 4;
   Byte_Unit     : constant := 256;
   Vi_Lib_Prefix : constant String := "<vilib>";

   function In_Link (L : Link_Row; Parts : Link_Part_Row_Array) return Boolean is
     (Big (L.Parts_First) + Big (L.Parts_Count) <= Parts'Length);

   procedure Bounds (Links : Link_Row_Array; Parts : Link_Part_Row_Array; Paths : out Length; Components : out Length)
   is
   begin
      Paths := 0;
      Components := 0;
      for L of Links loop
         if In_Link (L, Parts) then
            for P in Big (L.Parts_First) .. Big (L.Parts_First) + Big (L.Parts_Count) - 1 loop
               if Parts (P).Kind = Path_Kind then
                  if Paths = Length'Last or else Big (Parts (P).Content.Len) > Length'Last - Components then
                     Paths := Length'Last;
                     Components := Length'Last;
                     return;
                  end if;
                  Paths := Paths + 1;
                  Components := Components + Big (Parts (P).Content.Len);
               end if;
            end loop;
         end if;
      end loop;
   end Bounds;

   procedure Names (Links : Link_Row_Array; Parts : Link_Part_Row_Array; Out_Names : in out Dependency_Name_Row_Array) is
      Found : Dependency_Name_Row;
   begin
      for K in Links'Range loop
         Found := (Link => U32 (K), Texts_First => 0, Texts_Count => 0);
         if In_Link (Links (K), Parts) then
            for P in Big (Links (K).Parts_First) .. Big (Links (K).Parts_First) + Big (Links (K).Parts_Count) - 1 loop
               if Parts (P).Kind = Name_Kind then
                  Found.Texts_First := Parts (P).Value;
                  Found.Texts_Count := Parts (P).Extent;
                  exit;
               end if;
            end loop;
         end if;
         Out_Names (K) := Found;
      end loop;
   end Names;

   function Be16 (Pool : Byte_Array; At_Offset : Big) return Big is
     (Big (Pool (At_Offset)) * Byte_Unit + Big (Pool (At_Offset + 1)))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, 2);

   procedure Decode
     (Pool    : Byte_Array;
      S       : Span;
      Texts   : in out Text_Array;
      Made    : in out Length;
      Base    : out Path_Base)
   with
     Pre  => Texts'First = 0 and then Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len))
       and then Made <= Texts'Length,
     Post => Made <= Texts'Length and then Made >= Made'Old
   is
      At_Offset : constant Big := Big (S.First);
      Len       : constant Big := Big (S.Len);
      Mark      : constant Length := Made;
      Pos       : Big := Components_At;
      Count     : Big;
      Raw       : Big;
   begin
      Base := Other_Base;
      if Len < Components_At then
         return;
      end if;
      Count := Be16 (Pool, At_Offset + Count_At);
      for I in 1 .. Count loop
         pragma Loop_Invariant (Pos in Components_At .. Len and then Made <= Texts'Length and then Mark <= Made);
         if Pos >= Len or else Pos + 1 + Big (Pool (At_Offset + Pos)) > Len then
            Made := Mark;
            return;
         end if;
         if Made = Texts'Length then
            Made := Mark;
            return;
         end if;
         Texts (Made) := (Content => (First => U32 (At_Offset + Pos + 1), Len => U32 (Pool (At_Offset + Pos))));
         Made := Made + 1;
         Pos := Pos + 1 + Big (Pool (At_Offset + Pos));
      end loop;
      Raw := Be16 (Pool, At_Offset + Type_At);
      Base := (if Raw < Path_Base'Pos (Other_Base) then Path_Base'Val (Raw) else Other_Base);
   end Decode;

   function Starts_Vi_Lib (Pool : Byte_Array; S : Span) return Boolean is
     (Pool'First = 0 and then Big (S.Len) >= Vi_Lib_Prefix'Length
      and then (for all K in Vi_Lib_Prefix'Range =>
                  Pool (Big (S.First) + Big (K - Vi_Lib_Prefix'First)) = Character'Pos (Vi_Lib_Prefix (K))))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len));

   procedure Paths
     (Links     : Link_Row_Array;
      Parts     : Link_Part_Row_Array;
      Pool      : Byte_Array;
      Out_Paths : in out Link_Path_Row_Array;
      Texts     : in out Text_Array;
      Counts    : out Link_Counts)
   is
      First   : Length;
      Base    : Path_Base;
      Vi_Lib  : U32;
      Part    : Link_Part_Row;
   begin
      Counts := (others => 0);
      for K in Links'Range loop
         pragma Loop_Invariant (Counts.Paths <= Out_Paths'Length and then Counts.Parts <= Texts'Length);
         if In_Link (Links (K), Parts) then
            for P in Big (Links (K).Parts_First) .. Big (Links (K).Parts_First) + Big (Links (K).Parts_Count) - 1 loop
               pragma Loop_Invariant (Counts.Paths <= Out_Paths'Length and then Counts.Parts <= Texts'Length);
               Part := Parts (P);
               if Part.Kind = Path_Kind then
                  if Counts.Paths = Out_Paths'Length then
                     return;
                  end if;
                  First := Counts.Parts;
                  Base := Other_Base;
                  if Fits (Pool'Length, Big (Part.Content.First), Big (Part.Content.Len)) then
                     Decode (Pool, Part.Content, Texts, Counts.Parts, Base);
                  end if;
                  Vi_Lib := 0;
                  if Counts.Parts > First
                    and then Fits (Pool'Length, Big (Texts (First).Content.First), Big (Texts (First).Content.Len))
                    and then Starts_Vi_Lib (Pool, Texts (First).Content)
                  then
                     Vi_Lib := 1;
                  end if;
                  Out_Paths (Counts.Paths) :=
                    (Link => U32 (K), Part => U32 (P), Base => Code (Base), Parts_First => U32 (First),
                     Parts_Count => U32 (Counts.Parts - First), In_Vi_Lib => Vi_Lib);
                  Counts.Paths := Counts.Paths + 1;
               end if;
            end loop;
         end if;
      end loop;
   end Paths;

end Lw.Link_Paths;
