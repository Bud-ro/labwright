with Lw.Heap_Format; use Lw.Heap_Format;

package body Lw.Object_Walk is

   Rect_Len         : constant := 8;
   Printable_First  : constant U8 := 16#20#;
   Printable_End    : constant U8 := 16#7f#;
   Tab              : constant U8 := 16#09#;
   Line_Feed        : constant U8 := 16#0a#;
   Carriage_Return  : constant U8 := 16#0d#;
   Percent          : constant U8 := Character'Pos ('%');
   Transparent_Word : constant U32 := 16#1#;
   Transparent_Flag : constant U32 := 16#01#;
   Rgb_Mask         : constant U32 := 16#ff_ffff#;
   Flag_Unit        : constant U32 := 16#100_0000#;
   Byte_Unit        : constant := 256;

   function Valid (S : Walk_State; R : U32) return Boolean is (R /= None and then Big (R) < S.Objects);

   function Owner (Scopes : Scope_Array; S : Walk_State) return U32 is
     (if S.Depth = 0 then None else Scopes (S.Depth - 1).Owner)
   with Pre => S.Depth <= Scopes'Length and then Scopes'First = 0;

   procedure Push (Scopes : in out Scope_Array; S : in out Walk_State; Item : Scope_Row) with
     Pre  => S.Depth <= Scopes'Length and then Scopes'First = 0,
     Post => S.Depth <= Scopes'Length and then S.Objects = S.Objects'Old and then S.Refs = S.Refs'Old
   is
   begin
      if S.Depth = Scopes'Length then
         S.Failed := True;
         return;
      end if;
      Scopes (S.Depth) := Item;
      S.Depth := S.Depth + 1;
   end Push;

   procedure Close_List (C : in out Capture) is
   begin
      if C.Depth > 0 then
         C.Depth := C.Depth - 1;
      end if;
      if C.Run_Open and then C.Depth = 1 then
         C.Run_Open := False;
      end if;
      if C.Depth = 0 then
         C := Idle;
      end if;
   end Close_List;

   procedure Pop_One (Objects : in out Object_Row_Array; Scopes : Scope_Array; S : in out Walk_State) with
     Pre  => S.Depth in 1 .. Scopes'Length and then Scopes'First = 0 and then Objects'First = 0
       and then S.Objects <= Objects'Length,
     Post => S.Depth = S.Depth'Old - 1 and then S.Objects = S.Objects'Old and then S.Refs = S.Refs'Old
   is
      Top : constant Scope_Row := Scopes (S.Depth - 1);
   begin
      S.Depth := S.Depth - 1;
      if Top.Object /= None then
         if Big (Top.Object) < S.Objects then
            Objects (Big (Top.Object)).End_Of := U32 (S.Objects);
         end if;
      elsif Top.Closed and then S.Runs.Active then
         Close_List (S.Runs);
      end if;
   end Pop_One;

   procedure Pop_Ended (Objects : in out Object_Row_Array; Scopes : Scope_Array; S : in out Walk_State; At_Row : Big) with
     Pre  => S.Depth <= Scopes'Length and then Scopes'First = 0 and then Objects'First = 0
       and then S.Objects <= Objects'Length,
     Post => S.Depth <= S.Depth'Old and then S.Objects = S.Objects'Old and then S.Refs = S.Refs'Old
   is
   begin
      while S.Depth > 0 and then Big (Scopes (S.Depth - 1).Stop) <= At_Row loop
         pragma Loop_Invariant (S.Depth <= S.Depth'Loop_Entry and then S.Objects = S.Objects'Loop_Entry
                                and then S.Refs = S.Refs'Loop_Entry);
         pragma Loop_Variant (Decreases => S.Depth);
         Pop_One (Objects, Scopes, S);
      end loop;
   end Pop_Ended;

   procedure Open_Object
     (Rec     : Record_Row;
      At_Row  : Big;
      Objects : in out Object_Row_Array;
      Work    : in out Work_Array;
      Scopes  : in out Scope_Array;
      S       : in out Walk_State)
   with
     Pre  => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then S.Objects <= Objects'Length and then Scopes'First = 0 and then S.Depth <= Scopes'Length
       and then At_Row in 0 .. U32_Last,
     Post => S.Objects >= S.Objects'Old and then S.Objects <= Objects'Length and then S.Refs = S.Refs'Old
       and then S.Depth <= Scopes'Length
   is
      O   : constant U32 := Owner (Scopes, S);
      Row : constant Big := S.Objects;
      W   : Work_Row := Blank_Work;
      Obj : Object_Row := Blank_Object;
   begin
      if Row = Objects'Length then
         S.Failed := True;
         return;
      end if;
      Obj.Oid := Rec.Value;
      Obj.Record_Of := U32 (At_Row);
      Obj.Parent := None;
      Obj.End_Of := U32 (Row + 1);
      Obj.Class_Code := U16'Mod (Rec.Extent);
      Obj.Heap := Code (S.Kind);
      if Valid (S, O) then
         W.Origin := Work (Big (O)).Origin;
         Obj.Parent := O;
         Obj.Depth := Objects (Big (O)).Depth + 1;
      end if;
      Objects (Row) := Obj;
      Work (Row) := W;
      S.Objects := Row + 1;
      Push (Scopes, S, (Stop => Rec.Scope_End, Object => U32 (Row), Owner => U32 (Row),
                        Closed => not Has (Rec.Form, Unclosed), Id => Rec.Id));
   end Open_Object;

   procedure Open_List (Rec : Record_Row; Scopes : in out Scope_Array; S : in out Walk_State) with
     Pre  => S.Depth <= Scopes'Length and then Scopes'First = 0,
     Post => S.Depth <= Scopes'Length and then S.Objects = S.Objects'Old and then S.Refs = S.Refs'Old
   is
      O       : constant U32 := Owner (Scopes, S);
      Id_Low  : constant U8 := Id_Byte (Rec.Id);
   begin
      if S.Runs.Active then
         if S.Runs.Depth < Length'Last then
            S.Runs.Depth := S.Runs.Depth + 1;
         end if;
         if Id_Low = Entry_Group and then S.Runs.Depth = 2 then
            S.Runs.Run_Open := True;
         end if;
      end if;
      if O /= None and then not S.Runs.Active and then Id_Low = Font_Run_List then
         S.Runs := (Active => True, Owner => O, Depth => 1, Run_Open => False);
      end if;
      Push (Scopes, S, (Stop => Rec.Scope_End, Object => None, Owner => O, Closed => not Has (Rec.Form, Unclosed),
                        Id => Rec.Id));
   end Open_List;

   procedure Add_Reference
     (Rec    : Record_Row;
      At_Row : Big;
      O      : U32;
      Work   : in out Work_Array;
      Refs   : in out Reference_Row_Array;
      S      : in out Walk_State)
   with
     Pre  => Refs'First = 0 and then S.Refs <= Refs'Length and then Work'First = 0 and then S.Objects <= Work'Length
       and then At_Row in 0 .. U32_Last,
     Post => S.Refs <= Refs'Length and then S.Objects = S.Objects'Old and then S.Depth = S.Depth'Old
   is
   begin
      if S.Refs = Refs'Length then
         S.Failed := True;
         return;
      end if;
      Refs (S.Refs) := (Owner => O, Record_Of => U32 (At_Row), Target_Oid => Rec.Value, Target => None,
                        Kind => U32 (Rec.Id));
      S.Refs := S.Refs + 1;
      if Valid (S, O) and then Rec.Id = Dco_Ref and then not Work (Big (O)).Dco.Known then
         Work (Big (O)).Dco := (Known => True, Value => Rec.Value);
      end if;
   end Add_Reference;

   function Rgb (Value : U32) return U32 is
     (if Value = Transparent_Word or else ((Value and Rgb_Mask) = 0 and then Value / Flag_Unit = Transparent_Flag)
      then None
      else Value and Rgb_Mask);

   function Byte_Of (Value : U32; From_Low : Natural) return U8 is
     (case From_Low is
        when 0      => U8 (Value mod Byte_Unit),
        when 1      => U8 ((Value / Byte_Unit) mod Byte_Unit),
        when 2      => U8 ((Value / Byte_Unit ** 2) mod Byte_Unit),
        when others => U8 (Value / Byte_Unit ** 3))
   with Pre => From_Low <= 3;

   function Printable_Number (Value : U32; Width : U32) return Boolean is
     (Width in 1 .. Max_Number_Width
      and then (for all K in 0 .. Natural (Width) - 1 =>
                  Byte_Of (Value, K) >= Printable_First and then Byte_Of (Value, K) < Printable_End));

   procedure Color_Of (Id : U16; Kind : Heap_Kind; Which : out Color; Known : out Boolean) is
   begin
      Which := Background;
      Known := True;
      if Is_Attribute (Id, Background_Color) then
         return;
      elsif Is_Attribute (Id, Fg_Color) then
         Which := Foreground;
      elsif Is_Attribute (Id, Content_Color) then
         Which := Content;
      elsif (Kind = Diagram and then Is_Attribute (Id, Struct_Color))
        or else (Kind = Panel and then Is_Attribute (Id, Border_Color)) then
         Which := Chrome_Color;
      else
         Known := False;
      end if;
   end Color_Of;

   procedure Number_Record
     (Rec : Record_Row; O : U32; Objects : Object_Row_Array; Work : in out Work_Array; S : Walk_State)
   with
     Pre => Work'First = 0 and then Objects'First = 0 and then S.Objects <= Work'Length
       and then S.Objects <= Objects'Length
   is
      Value : constant U32 := (if Has (Rec.Form, Flag_Set) then 1 else Rec.Value);
      Which : Color;
      Known : Boolean;
   begin
      if not Valid (S, O) then
         return;
      end if;
      if S.Runs.Active and then S.Runs.Owner = O and then S.Runs.Run_Open
        and then (Is_Attribute (Rec.Id, Font_Run_Start) or else Is_Attribute (Rec.Id, Font_Run_Font))
      then
         return;
      end if;
      declare
         W : Work_Row renames Work (Big (O));
      begin
         if Is_Attribute (Rec.Id, Type_Desc_Index) then
            if not W.Type_Desc.Known then
               W.Type_Desc := (True, Value);
            end if;
         elsif Is_Attribute (Rec.Id, Obj_Flags) then
            if not W.Flags.Known then
               W.Flags := (True, Value);
            end if;
         elsif Is_Attribute (Rec.Id, Prim_Res_Id) and then Rec.Extent = Prim_Res_Bytes
           and then Is_Class (Objects (Big (O)).Class_Code, Primitive)
         then
            if not W.Primitive.Known then
               W.Primitive := (True, Value);
            end if;
         elsif Is_Attribute (Rec.Id, Short_Text) then
            if Printable_Number (Rec.Value, Rec.Extent) then
               if W.Label = No_Label then
                  W.Label := Short_Label;
               end if;
               if W.Short_Text = 0 then
                  W.Short_Text := Rec.Value;
               end if;
            end if;
         else
            Color_Of (Rec.Id, S.Kind, Which, Known);
            if Known and then W.Shade (Which) = None then
               W.Shade (Which) := Rgb (Value);
            end if;
         end if;
      end;
   end Number_Record;

   function Short_At (Pool : Byte_Array; At_Offset : Big) return Short is
     (Short (Big (Pool (At_Offset)) * Byte_Unit + Big (Pool (At_Offset + 1))
             - (if Pool (At_Offset) >= 16#80# then 2 ** 16 else 0)))
   with Pre => Fits (Pool'Length, At_Offset, 2) and then Pool'First = 0;

   procedure Bounds (Pool : Byte_Array; At_Offset : Big; W : in out Work_Row) with
     Pre => Fits (Pool'Length, At_Offset, Rect_Len) and then Pool'First = 0
   is
      L : Locals;
   begin
      for K in Side loop
         L (K) := Short_At (Pool, At_Offset + 2 * Side'Pos (K));
      end loop;
      W.Local := L;
      W.Bounded := True;
      W.Origin (Top) := W.Origin (Top) + Wrap (L (Top));
      W.Origin (Left) := W.Origin (Left) + Wrap (L (Left));
      W.Placed :=
        [Top    => W.Origin (Top),
         Left   => W.Origin (Left),
         Bottom => W.Origin (Top) + Wrap (L (Bottom)) - Wrap (L (Top)),
         Right  => W.Origin (Left) + Wrap (L (Right)) - Wrap (L (Left))];
   end Bounds;

   function Caption_Text (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean is
     (Pool'First = 0 and then Len > 0
      and then (for all K in At_Offset .. At_Offset + Len - 1 =>
                  Pool (K) >= Printable_First or else Pool (K) in Carriage_Return | Tab | Line_Feed))
   with Pre => Fits (Pool'Length, At_Offset, Len) and then Pool'First = 0;

   function Is_Letter (B : U8) return Boolean is
     (B in Character'Pos ('a') .. Character'Pos ('z') | Character'Pos ('A') .. Character'Pos ('Z'));

   function Integer_Format (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean with
     Pre => Fits (Pool'Length, At_Offset, Len) and then Pool'First = 0
   is
      K : Big := At_Offset;
   begin
      while K < At_Offset + Len and then Pool (K) /= Percent loop
         pragma Loop_Invariant (K in At_Offset .. At_Offset + Len - 1);
         pragma Loop_Variant (Increases => K);
         K := K + 1;
      end loop;
      if K = At_Offset + Len then
         return False;
      end if;
      for J in K + 1 .. At_Offset + Len - 1 loop
         if Is_Letter (Pool (J)) then
            return Pool (J) in Character'Pos ('b') | Character'Pos ('d') | Character'Pos ('o') | Character'Pos ('x')
                             | Character'Pos ('X');
         end if;
      end loop;
      return False;
   end Integer_Format;

   procedure Note_Evidence (Pool : Byte_Array; At_Offset : Big; Len : Big; Id_Low : U8; W : in out Work_Row) with
     Pre => Fits (Pool'Length, At_Offset, Len) and then Pool'First = 0
   is
   begin
      if Is_Op (Id_Low, Symbol_Name_Op) then
         W.Seen (Foreign) := True;
      elsif Is_Op (Id_Low, Path_Op) then
         W.Seen (Path_Evidence) := True;
      elsif Is_Op (Id_Low, String_Table_Op) then
         W.Seen (Items) := True;
      elsif Is_Op (Id_Low, Format_String_Op) and then not W.Seen (Numeric_Evidence) then
         W.Seen (Numeric_Evidence) := True;
         if Integer_Format (Pool, At_Offset, Len) then
            W.Seen (Integer_Evidence) := True;
         end if;
      end if;
   end Note_Evidence;

   procedure Bytes_Record (Rec : Record_Row; O : U32; Pool : Byte_Array; Work : in out Work_Array; S : Walk_State) with
     Pre => Work'First = 0 and then S.Objects <= Work'Length and then Pool'First = 0
   is
      Id_Low : constant U8 := Id_Byte (Rec.Id);
      At_Offset : constant Big := Big (Rec.Value);
      Len : constant Big := Big (Rec.Extent);
   begin
      if not Valid (S, O) or else not Has (Rec.Form, Opcode) or else not Fits (Pool'Length, At_Offset, Len) then
         return;
      end if;
      declare
         W : Work_Row renames Work (Big (O));
      begin
         if Is_Op (Id_Low, Bounds_Op) then
            if not W.Bounded and then Len = Rect_Len then
               Bounds (Pool, At_Offset, W);
            end if;
            return;
         elsif Is_Op (Id_Low, Caption_Op) then
            if W.Label = No_Label and then Caption_Text (Pool, At_Offset, Len) then
               W.Label := Caption;
               W.Text := (First => Rec.Value, Len => Rec.Extent);
            end if;
         elsif Is_Op (Id_Low, Size_Op) then
            W.Holds := True;
         end if;
         Note_Evidence (Pool, At_Offset, Len, Id_Low, W);
      end;
   end Bytes_Record;

   procedure Step
     (Rec     : Record_Row;
      At_Row  : Big;
      Pool    : Byte_Array;
      Objects : in out Object_Row_Array;
      Work    : in out Work_Array;
      Refs    : in out Reference_Row_Array;
      Scopes  : in out Scope_Array;
      S       : in out Walk_State)
   with
     Pre  => Fits (S, Objects, Work, Refs, Scopes) and then Pool'First = 0 and then At_Row in 0 .. U32_Last,
     Post => Fits (S, Objects, Work, Refs, Scopes) and then S.Objects >= S.Objects'Old
   is
      O : constant U32 := Owner (Scopes, S);
   begin
      if Rec.Shape = Code (Object) then
         Open_Object (Rec, At_Row, Objects, Work, Scopes, S);
      elsif Rec.Shape = Code (List) then
         Open_List (Rec, Scopes, S);
      elsif Rec.Shape = Code (Reference) then
         Add_Reference (Rec, At_Row, O, Work, Refs, S);
      elsif Rec.Shape = Code (Number) then
         Number_Record (Rec, O, Objects, Work, S);
      elsif Rec.Shape = Code (Counted) then
         Bytes_Record (Rec, O, Pool, Work, S);
      end if;
   end Step;

   procedure Walk_Heap
     (Records : Record_Array;
      Pool    : Byte_Array;
      First   : U32;
      Count   : U32;
      Objects : in out Object_Row_Array;
      Work    : in out Work_Array;
      Refs    : in out Reference_Row_Array;
      Scopes  : in out Scope_Array;
      S       : in out Walk_State)
   is
      Last : constant Big := Big (First) + Big (Count);
   begin
      S.Depth := 0;
      S.Runs := Idle;
      if Last > Records'Length then
         S.Failed := True;
         return;
      end if;
      for I in Big (First) .. Last loop
         pragma Loop_Invariant (Fits (S, Objects, Work, Refs, Scopes) and then S.Objects >= S.Objects'Loop_Entry);
         Pop_Ended (Objects, Scopes, S, I);
         exit when I = Last;
         Step (Records (I), I, Pool, Objects, Work, Refs, Scopes, S);
      end loop;
   end Walk_Heap;

end Lw.Object_Walk;
