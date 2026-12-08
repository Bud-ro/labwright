with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Spans;       use Lw.Spans;

package body Lw.Text_Walk is

   Selector_Ranges     : constant U8 := 16#56#;
   Selector_Ranges_Alt : constant U8 := 16#57#;
   Selector_Strings    : constant U8 := 16#58#;
   Case_Structure      : constant U16 := 16#2c#;

   function Valid (S : Text_State; R : U32) return Boolean is (R /= None and then Big (R) < S.Objects);

   function Owner (Scopes : Text_Scope_Array; S : Text_State) return U32 is
     (if S.Depth = 0 then None else Scopes (S.Depth - 1).Owner)
   with Pre => S.Depth <= Scopes'Length and then Scopes'First = 0;

   procedure Push (Scopes : in out Text_Scope_Array; S : in out Text_State; Item : Text_Scope) with
     Pre  => S.Depth <= Scopes'Length and then Scopes'First = 0,
     Post => S.Depth <= Scopes'Length and then S.Objects = S.Objects'Old and then S.Found = S.Found'Old
       and then S.Runs = S.Runs'Old and then S.Cap = S.Cap'Old
   is
   begin
      if S.Depth = Scopes'Length then
         S.Failed := True;
         return;
      end if;
      Scopes (S.Depth) := Item;
      S.Depth := S.Depth + 1;
   end Push;

   procedure Close_Runs (Work : in out Text_Work_Array; Runs : in out Run_Array; S : in out Text_State) with
     Pre  => Work'First = 0 and then Runs'First = 0 and then S.Runs <= Runs'Length and then S.Cap.First <= S.Runs,
     Post => S.Runs <= Runs'Length and then S.Cap.First <= S.Runs and then S.Objects = S.Objects'Old
       and then S.Found = S.Found'Old and then S.Depth = S.Depth'Old
   is
      C : Run_Capture renames S.Cap;
   begin
      if C.Depth > 0 then
         C.Depth := C.Depth - 1;
      end if;
      if C.Run_Open and then C.Depth = 1 then
         if S.Runs < Runs'Length then
            Runs (S.Runs) := (Start => C.Start, Font => C.Font);
            S.Runs := S.Runs + 1;
         else
            S.Failed := True;
         end if;
         C.Run_Open := False;
      end if;
      if C.Depth /= 0 then
         return;
      end if;
      if S.Runs > C.First and then Valid (S, C.Owner) and then Big (C.Owner) < Work'Length
        and then Work (Big (C.Owner)).Runs_Count = 0
      then
         Work (Big (C.Owner)).Runs_First := U32 (C.First);
         Work (Big (C.Owner)).Runs_Count := U32 (S.Runs - C.First);
      else
         S.Runs := C.First;
      end if;
      C := Idle;
   end Close_Runs;

   procedure Pop_Ended
     (Work   : in out Text_Work_Array;
      Runs   : in out Run_Array;
      Scopes : Text_Scope_Array;
      S      : in out Text_State;
      At_Row : Big)
   with
     Pre  => Work'First = 0 and then Runs'First = 0 and then Scopes'First = 0 and then S.Depth <= Scopes'Length
       and then S.Runs <= Runs'Length and then S.Cap.First <= S.Runs,
     Post => S.Depth <= S.Depth'Old and then S.Runs <= Runs'Length and then S.Cap.First <= S.Runs
       and then S.Objects = S.Objects'Old and then S.Found = S.Found'Old
   is
      Top : Text_Scope;
   begin
      while S.Depth > 0 and then Big (Scopes (S.Depth - 1).Stop) <= At_Row loop
         pragma Loop_Invariant (S.Depth <= S.Depth'Loop_Entry and then S.Runs <= Runs'Length
                                and then S.Cap.First <= S.Runs and then S.Objects = S.Objects'Loop_Entry
                                and then S.Found = S.Found'Loop_Entry);
         pragma Loop_Variant (Decreases => S.Depth);
         Top := Scopes (S.Depth - 1);
         S.Depth := S.Depth - 1;
         if Top.Capture then
            S.Selector := None;
         end if;
         if Top.Object = None and then Top.Closed and then S.Cap.Active then
            Close_Runs (Work, Runs, S);
         end if;
      end loop;
   end Pop_Ended;

   procedure Open_Object (Rec : Record_Row; Scopes : in out Text_Scope_Array; S : in out Text_State) with
     Pre  => S.Depth <= Scopes'Length and then Scopes'First = 0 and then S.Objects <= U32_Last - 1,
     Post => S.Depth <= Scopes'Length and then S.Objects = S.Objects'Old + 1 and then S.Found = S.Found'Old
       and then S.Runs = S.Runs'Old and then S.Cap = S.Cap'Old
   is
      Row : constant U32 := U32 (S.Objects);
   begin
      S.Objects := S.Objects + 1;
      Push (Scopes, S, (Stop => Rec.Scope_End, Object => Row, Owner => Row, Closed => not Has (Rec.Form, Unclosed),
                        Capture => False, Id => Rec.Id));
   end Open_Object;

   procedure Open_List
     (Rec     : Record_Row;
      Objects : Object_Row_Array;
      Scopes  : in out Text_Scope_Array;
      S       : in out Text_State)
   with
     Pre  => S.Depth <= Scopes'Length and then Scopes'First = 0 and then Objects'First = 0
       and then S.Objects <= Objects'Length and then S.Cap.First <= S.Runs,
     Post => S.Depth <= Scopes'Length and then S.Objects = S.Objects'Old and then S.Found = S.Found'Old
       and then S.Runs = S.Runs'Old and then S.Cap.First <= S.Runs
   is
      O       : constant U32 := Owner (Scopes, S);
      Id_Low  : constant U8 := Id_Byte (Rec.Id);
      Capture : Boolean := False;
   begin
      if Valid (S, O) and then S.Selector = None and then S.Kind = Diagram
        and then Objects (Big (O)).Class_Code = Case_Structure
        and then Id_Low in Selector_Ranges | Selector_Ranges_Alt | Selector_Strings
      then
         Capture := True;
         S.Selector := O;
      end if;
      if S.Cap.Active then
         if S.Cap.Depth < Length'Last then
            S.Cap.Depth := S.Cap.Depth + 1;
         end if;
         if Id_Low = Entry_Group and then S.Cap.Depth = 2 then
            S.Cap.Run_Open := True;
            S.Cap.Start := 0;
            S.Cap.Font := 0;
         end if;
      end if;
      if O /= None and then not S.Cap.Active and then Id_Low = Font_Run_List then
         S.Cap := (Active => True, Owner => O, Depth => 1, Run_Open => False, First => S.Runs, Start => 0, Font => 0);
      end if;
      Push (Scopes, S, (Stop => Rec.Scope_End, Object => None, Owner => O, Closed => not Has (Rec.Form, Unclosed),
                        Capture => Capture, Id => Rec.Id));
   end Open_List;

   procedure Number_Record
     (Rec : Record_Row; O : U32; Objects : Object_Row_Array; Work : in out Text_Work_Array; S : in out Text_State)
   with
     Pre  => Work'First = 0 and then Objects'First = 0 and then S.Objects <= Work'Length
       and then S.Objects <= Objects'Length,
     Post => S.Objects = S.Objects'Old and then S.Found = S.Found'Old and then S.Runs = S.Runs'Old
       and then S.Depth = S.Depth'Old and then S.Cap.First = S.Cap.First'Old
   is
      Value : constant U32 := (if Has (Rec.Form, Flag_Set) then 1 else Rec.Value);
   begin
      if not Valid (S, O) then
         return;
      end if;
      if S.Cap.Active and then S.Cap.Owner = O and then S.Cap.Run_Open
        and then (Is_Attribute (Rec.Id, Font_Run_Start) or else Is_Attribute (Rec.Id, Font_Run_Font))
      then
         if Is_Attribute (Rec.Id, Font_Run_Start) then
            S.Cap.Start := Value;
         else
            S.Cap.Font := Value;
         end if;
         return;
      end if;
      if Is_Attribute (Rec.Id, Label_Mode) and then Is_Class (Objects (Big (O)).Class_Code, Text_Label)
        and then not Work (Big (O)).Mode.Known
      then
         Work (Big (O)).Mode := (True, Value);
      end if;
   end Number_Record;

   procedure Kind_For (Id_Low : U8; Kind : out Text_Kind; Known : out Boolean) is
   begin
      Known := True;
      Kind := Help;
      if Is_Op (Id_Low, Description_Op) then
         Kind := Help;
      elsif Is_Op (Id_Low, Format_String_Op) then
         Kind := Format;
      elsif Is_Op (Id_Low, Plot_Name_Op) then
         Kind := Plot_Name;
      elsif Is_Op (Id_Low, Symbol_Name_Op) then
         Kind := Symbol;
      elsif Is_Op (Id_Low, Method_Name_Op) then
         Kind := Method;
      elsif Is_Op (Id_Low, Item_Label_Op) then
         Kind := Item_Label;
      else
         Known := False;
      end if;
   end Kind_For;

   function In_Entry_Of (Scopes : Text_Scope_Array; S : Text_State; List_Id : U16) return Boolean is
     (S.Depth >= 2 and then Scopes (S.Depth - 1).Id = U16 (Entry_Group) and then Scopes (S.Depth - 2).Id = List_Id)
   with Pre => S.Depth <= Scopes'Length and then Scopes'First = 0;

   function In_List_Of (Scopes : Text_Scope_Array; S : Text_State; First_Id, Last_Id : U16) return Boolean is
     (S.Depth >= 1 and then Scopes (S.Depth - 1).Id in First_Id .. Last_Id)
   with Pre => S.Depth <= Scopes'Length and then Scopes'First = 0;

   procedure Bytes_Record
     (Rec     : Record_Row;
      At_Row  : Big;
      O       : U32;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Work    : in out Text_Work_Array;
      Found   : in out Found_Array;
      Scopes  : Text_Scope_Array;
      S       : in out Text_State)
   with
     Pre  => Work'First = 0 and then Objects'First = 0 and then Found'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then S.Objects <= Work'Length and then S.Objects <= Objects'Length
       and then S.Found <= Found'Length and then S.Depth <= Scopes'Length and then At_Row in 0 .. U32_Last,
     Post => S.Objects = S.Objects'Old and then S.Found <= Found'Length and then S.Runs = S.Runs'Old
       and then S.Depth = S.Depth'Old and then S.Cap = S.Cap'Old
   is
      Id_Low : constant U8 := Id_Byte (Rec.Id);
      Kind   : Text_Kind;
      Known  : Boolean;
      Text   : Span := (First => Rec.Value, Len => Rec.Extent);
   begin
      if not Valid (S, O) or else not Has (Rec.Form, Opcode) then
         return;
      end if;
      if O /= S.Selector and then Is_Op (Id_Low, String_Table_Op) and then Work (Big (O)).String_Table = None then
         Work (Big (O)).String_Table := U32 (At_Row);
      end if;
      if Rec.Extent = 0 then
         return;
      end if;
      Kind_For (Id_Low, Kind, Known);
      if not Known or else (Kind = Plot_Name and then In_Entry_Of (Scopes, S, Graph_Value_List))
        or else (Kind = Help and then In_List_Of (Scopes, S, Ring_Value_List, Ring_Value_List))
        or else (Kind = Item_Label and then In_List_Of (Scopes, S, Std_Num_Min_List, Std_Num_Inc_List))
        or else (Kind = Item_Label and then In_Entry_Of (Scopes, S, Plot_Image_List))
      then
         return;
      end if;
      if Kind = Help then
         if not Fits (Pool'Length, Big (Text.First), Big (Text.Len)) then
            return;
         end if;
         Text := Trimmed (Pool, Text);
         if Text.Len = 0 then
            return;
         end if;
         if Is_Class (Objects (Big (O)).Class_Code, Tip_Strip) then
            Kind := Tip;
         end if;
      end if;
      if S.Found = Found'Length then
         S.Failed := True;
         return;
      end if;
      Found (S.Found) := (Object => O, Kind => Code (Kind), Record_Of => U32 (At_Row), Text => Text);
      S.Found := S.Found + 1;
   end Bytes_Record;

   procedure Step
     (Rec     : Record_Row;
      At_Row  : Big;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Work    : in out Text_Work_Array;
      Found   : in out Found_Array;
      Scopes  : in out Text_Scope_Array;
      S       : in out Text_State)
   with
     Pre  => Work'First = 0 and then Objects'First = 0 and then Found'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then Work'Length = Objects'Length and then S.Objects <= Objects'Length
       and then S.Found <= Found'Length and then S.Depth <= Scopes'Length and then At_Row in 0 .. U32_Last
       and then S.Cap.First <= S.Runs,
     Post => S.Objects <= Objects'Length and then S.Found <= Found'Length and then S.Runs = S.Runs'Old
       and then S.Depth <= Scopes'Length and then S.Cap.First <= S.Runs
   is
      O : constant U32 := Owner (Scopes, S);
   begin
      if Rec.Shape = Code (Object) then
         if S.Objects = Objects'Length then
            S.Failed := True;
            return;
         end if;
         Open_Object (Rec, Scopes, S);
      elsif Rec.Shape = Code (List) then
         Open_List (Rec, Objects, Scopes, S);
      elsif Rec.Shape = Code (Number) then
         Number_Record (Rec, O, Objects, Work, S);
      elsif Rec.Shape = Code (Counted) then
         Bytes_Record (Rec, At_Row, O, Pool, Objects, Work, Found, Scopes, S);
      end if;
   end Step;

   procedure Walk_Heap
     (Records : Record_Array;
      Pool    : Byte_Array;
      First   : U32;
      Count   : U32;
      Objects : Object_Row_Array;
      Work    : in out Text_Work_Array;
      Found   : in out Found_Array;
      Runs    : in out Run_Array;
      Scopes  : in out Text_Scope_Array;
      S       : in out Text_State)
   is
      Last : constant Big := Big (First) + Big (Count);
   begin
      S.Depth := 0;
      S.Selector := None;
      S.Cap := Idle;
      S.Cap.First := S.Runs;
      if Last > Records'Length then
         S.Failed := True;
         return;
      end if;
      for I in Big (First) .. Last loop
         pragma Loop_Invariant (Fits (S, Objects, Work, Found, Runs, Scopes));
         Pop_Ended (Work, Runs, Scopes, S, I);
         exit when I = Last;
         Step (Records (I), I, Pool, Objects, Work, Found, Scopes, S);
      end loop;
   end Walk_Heap;

end Lw.Text_Walk;
