with Lw;            use Lw;
with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;

package body Draw_Laws is

   package Draws is new Rows_Of (Draw_Row, T_Draw);
   package Objects is new Rows_Of (Object_Row, T_Object);

   Heap_Diagram : constant := 0;
   Heap_Panel : constant := 1;
   Draw_Wire_Terminal : constant := 16;
   Draw_Glyph : constant := 32;
   Part_Arrow : constant := 3;
   Part_Strip : constant := 4;
   Role_Structure : constant := 2;

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   procedure Draw_Rows_Grouped (C : in out Context) is
      Nd, No : U32;
      D      : constant Draws.Row_Access := Draws.Get (C, Nd);
      O      : constant Objects.Row_Access := Objects.Get (C, No);
      Done   : array (0 .. Row_Index'Base (No)) of Boolean := [others => False];
      Root   : U32 := None;
      Panels : Boolean := False;
      R      : U32;
   begin
      for I in 0 .. Last (Nd) loop
         R := D (I).Object;
         while O (Row_Index (R)).Parent /= None loop
            R := O (Row_Index (R)).Parent;
         end loop;
         if R /= Root then
            if Root /= None then
               Done (Row_Index'Base (Root)) := True;
            end if;
            if Done (Row_Index'Base (R)) then
               Fail (C, T_Draw, U32 (I), "the diagram or panel of root " & Img (U64 (R)) & " resumes");
            end if;
            if O (Row_Index (R)).Heap = Heap_Panel then
               Panels := True;
            end if;
            if Panels and then O (Row_Index (R)).Heap = Heap_Diagram then
               Fail (C, T_Draw, U32 (I), "a diagram after a panel");
            end if;
            Root := R;
         end if;
      end loop;
   end Draw_Rows_Grouped;

   procedure Draw_Rows_Say_What (C : in out Context) is
      Nd : U32;
      D  : constant Draws.Row_Access := Draws.Get (C, Nd);
   begin
      for I in 0 .. Last (Nd) loop
         if (D (I).Wire /= None) /= ((D (I).Flags and Draw_Wire_Terminal) /= 0) then
            Fail (C, T_Draw, U32 (I), "flags " & Hex (U64 (D (I).Flags)) & " and wire " & Img (U64 (D (I).Wire)));
         end if;
         if D (I).Glyph /= None and then (D (I).Flags and Draw_Glyph) = 0 then
            Fail (C, T_Draw, U32 (I), "flags " & Hex (U64 (D (I).Flags)) & " and glyph " & Img (U64 (D (I).Glyph)));
         end if;
         if D (I).Target /= None and then D (I).Part /= Part_Arrow then
            Fail (C, T_Draw, U32 (I), "part " & Img (U64 (D (I).Part)) & " with a target");
         end if;
      end loop;
   end Draw_Rows_Say_What;

   procedure Selector_Strips_On_Structures (C : in out Context) is
      Nd, No : U32;
      D      : constant Draws.Row_Access := Draws.Get (C, Nd);
      O      : constant Objects.Row_Access := Objects.Get (C, No);
      P      : U32;
   begin
      for I in 0 .. Last (Nd) loop
         if D (I).Part = Part_Strip then
            P := O (Row_Index (D (I).Object)).Parent;
            if P = None or else O (Row_Index (P)).Role /= Role_Structure then
               Fail (C, T_Draw, U32 (I), "a strip of object " & Img (U64 (D (I).Object)) & ", which no structure holds");
            end if;
         end if;
      end loop;
   end Selector_Strips_On_Structures;

   procedure Bounded_Objects_Drawn (C : in out Context) is
      Nd, No : U32;
      D      : constant Draws.Row_Access := Draws.Get (C, Nd);
      O      : constant Objects.Row_Access := Objects.Get (C, No);
      Drawn  : array (0 .. Row_Index'Base (No)) of Boolean := [others => False];
   begin
      for I in 0 .. Last (Nd) loop
         Drawn (Row_Index'Base (D (I).Object)) := True;
      end loop;
      for I in 0 .. Last (No) loop
         if O (I).Has_Bounds /= 0 and then not Drawn (I) then
            Tally (C, U64 (O (I).Role));
         end if;
      end loop;
   end Bounded_Objects_Drawn;

   function Draw_Laws return Law_List is
     [(Name => S ("draw_rows_grouped"),
       Statement => S ("the draw rows of each diagram and panel are contiguous, the diagrams first"),
       Needs => Tables ([T_Draw, T_Object]), Check => Draw_Rows_Grouped'Access, others => <>),
      (Name => S ("draw_rows_say_what"),
       Statement => S ("a draw row names a wire exactly when it is a wire terminal square, a glyph only when it is a glyph, and a target only when it is an arrow"),
       Needs => Tables ([T_Draw]), Check => Draw_Rows_Say_What'Access, others => <>),
      (Name => S ("selector_strips_on_structures"),
       Statement => S ("a selector label strip is drawn only for a label a structure holds"),
       Needs => Tables ([T_Draw, T_Object]), Check => Selector_Strips_On_Structures'Access, others => <>),
      (Name => S ("bounded_objects_drawn"),
       Statement => S ("the bounded objects with no draw row, by role, equal the pinned table"),
       Needs => Tables ([T_Object, T_Draw]), Check => Bounded_Objects_Drawn'Access, Key => Enum_Key,
       Key_Enum => S ("lw_class_role"),
       Pins => S ("role_unknown=1383;role_root=10067;role_structure=28248;role_node=66229;role_terminal=294607" &
                  ";role_terminal_cluster=143104;role_wire=39301;role_decoration=196037;role_pane=1" &
                  ";role_container=295;role_part=595212"), others => <>)];

end Draw_Laws;
